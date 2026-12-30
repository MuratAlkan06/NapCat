// AppKit, not Foundation (CLT cross-import overlay — PLAN.md decision log).
import AppKit
import Testing
@testable import NapCat

/// P5 persistence audit: PLAN.md §11's settings round-trip through
/// UserDefaults, key strings are locked (a silent rename would orphan every
/// user's stored settings), and out-of-range stored values read back sane.
@MainActor
struct PersistenceTests {
    /// §11's complete key set, byte-locked. Launch-at-login is deliberately
    /// absent: SMAppService is the source of truth, nothing in defaults.
    @Test func defaultsKeyStringsAreLocked() {
        #expect(DefaultsKey.limit == "limit")
        #expect(DefaultsKey.limitEnabled == "limitEnabled")
        #expect(DefaultsKey.stayAwakeIntent == "stayAwakeIntent")
        #expect(DefaultsKey.heatWarningAcknowledged == "heatWarningAcknowledged")
        #expect(DefaultsKey.debugBattery == "debugBattery")
        // Track B / B2 (lid-close alert) — the keys the lid-guard feature
        // adds; cooldown, budgets, and paths stay code constants. The topic and
        // server keys replaced `lidGuardRecipient` in the B4 ntfy swap; since
        // issue #103 the topic is in the keychain and its key is retired.
        #expect(DefaultsKey.lidGuardEnabled == "lidGuardEnabled")
        #expect(DefaultsKey.lidGuardNtfyServer == "lidGuardNtfyServer")
        #expect(DefaultsKey.lidGuardPrimedAt == "lidGuardPrimedAt")
        // Track C (Claude finish alert) — ONE toggle; it shares the lid-guard
        // topic / server / primed-at above instead of adding its own.
        #expect(DefaultsKey.claudeFinishAlertEnabled == "claudeFinishAlertEnabled")
        // Issue #34 — the session alerts' run floor (finish + waiting).
        #expect(DefaultsKey.finishAlertMinimumRunSeconds == "finishAlertMinimumRunSeconds")
        // AMENDED (#420, deliberate): whether session alerts may name their
        // project (default off) joined the set (was: without it).
        #expect(DefaultsKey.alertProjectNamesEnabled == "alertProjectNamesEnabled")
        // F3 stage 1 — the phone transport toggle (default off).
        #expect(DefaultsKey.phoneTransportEnabled == "phoneTransportEnabled")
        // Slice W (issue #78) — the Settings window's last pane (UI state).
        #expect(DefaultsKey.settingsSelectedPane == "settingsSelectedPane")
        // Issue #111 — the update check's three keys (the interval, the host
        // and the cap are code constants).
        #expect(DefaultsKey.updateCheckAutoEnabled == "updateCheckAutoEnabled")
        #expect(DefaultsKey.updateCheckLastAttempt == "updateCheckLastAttempt")
        #expect(DefaultsKey.updateCheckLatestTag == "updateCheckLatestTag")
        // #326: the remote-approvals switch (default off; off is the
        // kill switch), under its own key since an answer can reach a dialog.
        #expect(DefaultsKey.remoteApprovalsAnswersEnabled == "remoteApprovalsAnswersEnabled")
        // F4 slice S-PAIR-C1 (#168): the pairing record's NAME, never its nonce.
        #expect(DefaultsKey.pairingRecordToDelete == "pairingRecordToDelete")
        // #303: the prompt lifetime, in seconds.
        #expect(DefaultsKey.remoteApprovalsPromptLifetimeSeconds == "remoteApprovalsPromptLifetimeSeconds")
        // #309: whether closing the lid locks the Mac while Stay Awake is on.
        #expect(DefaultsKey.lidCloseLockEnabled == "lidCloseLockEnabled")
        // #312: the remembered prompts (prompt IDs and times only).
        #expect(DefaultsKey.remoteApprovalsRememberedPrompts == "remoteApprovalsRememberedPrompts")
        // #268: the outstanding-Unpair record's second copy (a digest or
        // `unknown`, no secret).
        #expect(DefaultsKey.remoteApprovalsUnpairOutstanding == "remoteApprovalsUnpairOutstanding")
        // Stop remote control: whether a remote stop is in force (a Bool).
        #expect(DefaultsKey.remoteControlStopped == "remoteControlStopped")
        // F4 replies: whether Replies are switched on (default off).
        #expect(DefaultsKey.remoteApprovalsRepliesEnabled == "remoteApprovalsRepliesEnabled")
        // #394: which fixed line says that NapCat turned Replies off (one of
        // three closed codes).
        #expect(DefaultsKey.remoteApprovalsRepliesOffNote == "remoteApprovalsRepliesOffNote")
        // #388: the slots whose reply records are to be deleted (IDs only).
        #expect(DefaultsKey.remoteApprovalsRememberedReplies == "remoteApprovalsRememberedReplies")
        // The 2026-10-18 redesign's `menuPanelStyle` scaffold is no longer a
        // live key — retired at the design freeze (RetiredDefaultsKey).
    }

    /// Issue #111: the automatic-check toggle reads unset as ON without
    /// writing it; what the controller writes reads back (an integer written
    /// by hand reads as its seconds), and the choice survives a relaunch.
    @Test func updateCheckKeysRoundTrip() {
        withDefaults { defaults in
            let running = ReleaseVersion(bundleVersion: "1.6.0")!
            let first = UpdateCheckController(running: running, defaults: defaults, checker: ScriptedReleaseChecker())
            #expect(first.autoEnabled)
            #expect(defaults.object(forKey: DefaultsKey.updateCheckAutoEnabled) == nil, "the default is computed")
            first.setAutoEnabled(false)
            #expect(!UpdateCheckController(running: running, defaults: defaults, checker: ScriptedReleaseChecker())
                .autoEnabled, "survives a relaunch")
            first.setAutoEnabled(true)
            #expect(defaults.bool(forKey: DefaultsKey.updateCheckAutoEnabled))

            let key = DefaultsKey.updateCheckLastAttempt
            #expect(first.lastAttempt == nil)
            defaults.set(1_800_000_000.5, forKey: key)
            #expect(first.lastAttempt == 1_800_000_000.5)
            defaults.set(1_700_000_000, forKey: key)
            #expect(first.lastAttempt == 1_700_000_000)
            defaults.set("yesterday", forKey: key)
            #expect(first.lastAttempt == nil, "junk reads as never — it can only make a check due")

            defaults.set("v1.7.0", forKey: DefaultsKey.updateCheckLatestTag)
            #expect(first.knownNewer?.tag == "v1.7.0")
        }
    }

    /// #309: the lid-close lock's switch reads unset as ON without writing
    /// it; a stored false reads OFF and survives a relaunch; text or data
    /// read ON (it fails toward locking); 0 reads OFF; and the setter writes
    /// this one key alone.
    @Test func theLidCloseLockSwitchRoundTrips() {
        withSuite { defaults, suite in
            let key: String = DefaultsKey.lidCloseLockEnabled
            @MainActor func controller() -> LidLockController {
                LidLockController(defaults: defaults, source: FakeLidStateSource(), stayAwakeMirror: ObservedStayAwakeMirror(),
                                  lockAvailable: { true }, otherDisplayOnline: { false }, screenLocked: { false },
                                  now: { 1_800_000_000 })
            }
            let first = controller()
            #expect(first.isEnabled)
            #expect(defaults.object(forKey: key) == nil, "the default is computed")
            first.setLidCloseLockEnabled(false)
            #expect(!first.isEnabled)
            #expect(!controller().isEnabled, "survives a relaunch")
            let written: [String] = defaults.persistentDomain(forName: suite).map { Array($0.keys) } ?? []
            #expect(written == [key], "the setter writes this key alone")

            defaults.set("NO", forKey: key)
            #expect(first.isEnabled, "text reads ON")
            defaults.set(Data([0]), forKey: key)
            #expect(first.isEnabled, "data reads ON")
            defaults.set(0, forKey: key)
            #expect(!first.isEnabled, "0 reads OFF")
            defaults.set(1, forKey: key)
            #expect(first.isEnabled)
            first.setLidCloseLockEnabled(true)
            #expect(defaults.object(forKey: key) as? Bool == true)
        }
    }

    /// Track C toggle: unset reads as OFF (the feature never auto-arms), the
    /// default is computed rather than eagerly written, and a stored value
    /// survives a relaunch (a second controller on the same defaults).
    @Test func claudeFinishAlertDefaultsFalseAndRoundTrips() {
        withDefaults { defaults in
            let first = LidGuardHarness(defaults: defaults, sender: RecordingMessageSender())
            #expect(!first.controller.finishAlertEnabled)
            #expect(first.controller.finishAlertArmingState == .off)
            #expect(defaults.object(forKey: DefaultsKey.claudeFinishAlertEnabled) == nil,
                    "the default is computed, not eagerly written")

            first.controller.setFinishAlertEnabled(true)
            #expect(defaults.bool(forKey: DefaultsKey.claudeFinishAlertEnabled))
            #expect(LidGuardHarness(defaults: defaults, sender: RecordingMessageSender())
                .controller.finishAlertEnabled, "survives a relaunch")
            // Its own key: the lid-guard toggle is untouched.
            #expect(defaults.object(forKey: DefaultsKey.lidGuardEnabled) == nil)

            first.controller.setFinishAlertEnabled(false)
            #expect(!LidGuardHarness(defaults: defaults, sender: RecordingMessageSender())
                .controller.finishAlertEnabled)
        }
    }

    /// Issue #34: the session alerts' run floor, through the controller the
    /// app builds (`makeIfEnabled`, on an isolated suite — the controller is
    /// never reconciled, so nothing is watched). Unset reads as 60 and is not
    /// eagerly written; a stored value is clamped on READ (29 → 30, 601 →
    /// 600) and junk reads as 60, and the read never rewrites what is stored
    /// (29 stays 29, junk stays junk). Every read is LIVE: the one controller
    /// built at launch follows each later write — no rebuild, so no restart.
    @Test func finishAlertMinimumRunDefaultsTo60AndClampsOnRead() {
        withLidGuardHarness { lid in
            let built = FinishAlertController.makeIfEnabled(
                debugBattery: false, lidGuard: lid.controller, sender: RecordingMessageSender(),
                connectivity: ConnectivitySimulator(), stayAwakeMirror: ObservedStayAwakeMirror(),
                defaults: lid.defaults)
            guard let finish = built else {
                Issue.record("makeIfEnabled must build the controller here")
                return
            }
            #expect(finish.minimumRunSeconds == 60)
            #expect(lid.defaults.object(forKey: DefaultsKey.finishAlertMinimumRunSeconds) == nil,
                    "the default is computed, not eagerly written")
            for (stored, expected) in [(29, 30), (30, 30), (120, 120), (600, 600), (601, 600), (0, 0), (1, 30), (-1, 30)] {
                lid.defaults.set(stored, forKey: DefaultsKey.finishAlertMinimumRunSeconds)
                #expect(finish.minimumRunSeconds == expected, "stored \(stored)")
                #expect(lid.defaults.object(forKey: DefaultsKey.finishAlertMinimumRunSeconds) as? Int == stored,
                        "reading never rewrites the stored \(stored)")
            }
            lid.defaults.set("junk", forKey: DefaultsKey.finishAlertMinimumRunSeconds)
            #expect(finish.minimumRunSeconds == 60, "a non-integer falls back to the default")
            #expect(lid.defaults.string(forKey: DefaultsKey.finishAlertMinimumRunSeconds) == "junk", "and stays as stored")
            lid.defaults.set(90.5, forKey: DefaultsKey.finishAlertMinimumRunSeconds)
            #expect(finish.minimumRunSeconds == 60, "so does a fraction")
            lid.defaults.removeObject(forKey: DefaultsKey.finishAlertMinimumRunSeconds)
            #expect(finish.minimumRunSeconds == 60, "missing again ⇒ the default")
        }
    }

    /// Issue #242: a stored 0 is "Immediately" — read as 0, never as the
    /// unset default — and it outlives the controller and the defaults
    /// object that read it: a controller built later (as at the next launch)
    /// over fresh defaults of the same domain reads 0 again. Stored
    /// 60 reads as 60 the same way, and reading never rewrites either value.
    @Test func aStoredZeroIsImmediatelyAndSurvivesARebuild() {
        withLidGuardHarness { lid in
            let first = ScratchDefaults()
            defer { first.discard() }
            @MainActor func build(_ defaults: UserDefaults) -> FinishAlertController? {
                FinishAlertController.makeIfEnabled(
                    debugBattery: false, lidGuard: lid.controller, sender: RecordingMessageSender(),
                    connectivity: ConnectivitySimulator(), stayAwakeMirror: ObservedStayAwakeMirror(),
                    defaults: defaults)
            }
            guard let unset = build(first) else {
                Issue.record("makeIfEnabled must build the controller here")
                return
            }
            #expect(unset.minimumRunSeconds == 60, "unset ⇒ the default")
            for stored in [0, 60] {
                first.set(stored, forKey: DefaultsKey.finishAlertMinimumRunSeconds)
                #expect(unset.minimumRunSeconds == stored, "read live: stored \(stored)")
                let relaunched = build(ScratchDefaults(over: first))
                #expect(relaunched?.minimumRunSeconds == stored, "a later controller reads \(stored) too")
                #expect(first.object(forKey: DefaultsKey.finishAlertMinimumRunSeconds) as? Int == stored,
                        "reading never rewrites the stored \(stored)")
            }
            first.set(0, forKey: DefaultsKey.finishAlertMinimumRunSeconds)
            #expect(first.object(forKey: DefaultsKey.finishAlertMinimumRunSeconds) != nil,
                    "a stored 0 is a value, not an absence")
            first.removeObject(forKey: DefaultsKey.finishAlertMinimumRunSeconds)
            #expect(unset.minimumRunSeconds == 60, "only removing it brings the default back")
        }
    }

    /// F3 stage 1 toggle: unset reads as OFF (alerts keep the ntfy path), the
    /// default is computed rather than eagerly written, and a stored value
    /// survives a relaunch (a second composite on the same defaults). Its own
    /// key: no ntfy setting is touched.
    @Test func phoneTransportDefaultsFalseAndRoundTrips() {
        withDefaults { defaults in
            let first = CompositeMessageSender(ntfy: RecordingMessageSender(), phone: RecordingMessageSender(),
                                               defaults: defaults, isEntitled: { false })
            #expect(!first.phoneTransportEnabled)
            #expect(defaults.object(forKey: DefaultsKey.phoneTransportEnabled) == nil,
                    "the default is computed, not eagerly written")

            first.setPhoneTransportEnabled(true)
            #expect(defaults.bool(forKey: DefaultsKey.phoneTransportEnabled))
            let relaunched = CompositeMessageSender(ntfy: RecordingMessageSender(), phone: RecordingMessageSender(),
                                                    defaults: defaults, isEntitled: { false })
            #expect(relaunched.phoneTransportEnabled, "survives a relaunch")
            for key in [DefaultsKey.lidGuardEnabled, RetiredDefaultsKey.lidGuardNtfyTopic, DefaultsKey.lidGuardNtfyServer,
                        DefaultsKey.lidGuardPrimedAt, DefaultsKey.claudeFinishAlertEnabled] {
                #expect(defaults.object(forKey: key) == nil, "'\(key)' was touched by the phone toggle")
            }

            first.setPhoneTransportEnabled(false)
            #expect(!relaunched.phoneTransportEnabled, "read live, never cached")
        }
    }

    /// S-PAIR-C1.5 (#170): the leftover pairing record's name is read from
    /// the app's OWN persistent domain only — the call `makeIfEnabled` makes,
    /// on an isolated suite. A value the defaults search list holds anywhere
    /// else (here, a registered default) is never read as one, and only text
    /// is.
    @Test func theLeftoverPairingNameIsReadFromTheAppsOwnDomainOnly() {
        let defaults = ScratchDefaults()
        let suite: String = defaults.suite
        defer { defaults.discard() }
        let key = DefaultsKey.pairingRecordToDelete
        let name = String(repeating: "ab", count: 32)
        defaults.register(defaults: [key: name])
        #expect(defaults.string(forKey: key) == name, "the search list sees the registered value")
        #expect(PairingController.rememberedName(in: defaults.persistentDomain(forName: suite)) == nil,
                "the app's own domain does not hold it")
        defaults.set(name, forKey: key)
        #expect(PairingController.rememberedName(in: defaults.persistentDomain(forName: suite)) == name)
        defaults.set(Data(name.utf8), forKey: key)
        #expect(PairingController.rememberedName(in: defaults.persistentDomain(forName: suite)) == nil, "only text")
        defaults.removeObject(forKey: key)
        #expect(PairingController.rememberedName(in: defaults.persistentDomain(forName: suite)) == nil)
        #expect(PairingController.rememberedName(in: nil) == nil, "no domain, no name")
    }

    /// #205: the remote-approvals toggle reads ON only when the app's OWN
    /// persistent domain holds a Bool `true` and the defaults search list
    /// agrees — the toggle factory's own reader (`storedToggle`), on an
    /// isolated suite. A `true` only elsewhere in the search list — a launch
    /// argument, another persistent domain (standing in for the global one,
    /// which no test writes), a registered default — reads OFF; an
    /// outranking `false` (a launch argument) vetoes the app's own `true`,
    /// and a lower one (a registered default) is shadowed by it. #316,
    /// #326: only the switch's own key is read. A value under either key
    /// it used before (`RetiredDefaultsKey`), in the app's own domain or a
    /// launch argument, never turns it on and never turns it off; and
    /// anything under the switch's key but a Bool `true` (or a 1, which
    /// bridges to it) reads off. The search list is `ScratchDefaults`'s,
    /// arguments and registered defaults included, in the preferences' own
    /// order (`theSearchListIsReadInOneOrderByBoth`).
    @Test func theRemoteApprovalsToggleReadsOnOnlyFromTheAppsOwnDomain() {
        let defaults = ScratchDefaults()
        let outside = ScratchDefaults()
        let suite: String = defaults.suite
        let other: String = outside.suite
        let key: String = DefaultsKey.remoteApprovalsAnswersEnabled
        let retired: [String] = [RetiredDefaultsKey.remoteApprovalsEnabled, RetiredDefaultsKey.remoteApprovalsSendingEnabled]
        let arguments: String = UserDefaults.argumentDomain
        let registration: String = UserDefaults.registrationDomain
        func put(_ value: Any?, in domain: String, as name: String) {
            var contents: [String: Any] = defaults.volatileDomain(forName: domain)
            contents[name] = value
            defaults.setVolatileDomain(contents, forName: domain)
        }
        func place(_ value: Any?, in domain: String) { put(value, in: domain, as: key) }
        func reads() -> Bool { RemoteApprovalsController.storedToggle(defaults, domain: suite) }
        defer {
            place(nil, in: arguments)
            place(nil, in: registration)
            for old in retired {
                put(nil, in: arguments, as: old)
                put(nil, in: registration, as: old)
            }
            defaults.removeSuite(named: other)
            outside.discard()
            defaults.discard()
        }
        #expect(!reads(), "unset")

        // A true only elsewhere: OFF.
        place(true, in: arguments)
        #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the argument")
        #expect(!reads(), "a launch argument never turns it on")
        place(nil, in: arguments)
        outside.set(true, forKey: key)
        defaults.addSuite(named: other)
        #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the other domain")
        #expect(!reads(), "another persistent domain never turns it on")
        defaults.removeSuite(named: other)
        place(true, in: registration)
        #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the registered default")
        #expect(!reads(), "a registered default never turns it on")

        // The app's own true: ON, unless a value that outranks it disagrees.
        defaults.set(true, forKey: key)
        #expect(reads())
        place(false, in: arguments)
        #expect(!reads(), "an outranking false vetoes it")
        place("YES", in: arguments)
        #expect(!reads(), "so does any outranking value but a Bool true, even YES")
        place(nil, in: arguments)
        place(false, in: registration)
        #expect(reads(), "a registered false sits below the app's own true")

        // Only a Bool true in the app's own domain.
        defaults.set("YES", forKey: key)
        #expect(!reads(), "only a Bool")
        defaults.set(false, forKey: key)
        #expect(!reads())
        defaults.set(true, forKey: key)
        #expect(!RemoteApprovalsController.storedToggle(defaults, domain: ""), "no bundle identifier, no domain: off")
        defaults.removeObject(forKey: key)
        #expect(!reads())

        // #316, #326: a true under either retired key never turns it on…
        place(nil, in: registration)
        #expect(defaults.object(forKey: key) == nil, "vacuity: nothing in the search list holds the switch's key")
        for old in retired {
            defaults.set(true, forKey: old)
            #expect(defaults.persistentDomain(forName: suite)?[old] as? Bool == true, "vacuity: the app's own domain holds \(old)")
            #expect(!reads(), "\(old) true, the switch's own unset")
            defaults.set(false, forKey: key)
            #expect(!reads(), "\(old) true, the switch's own false")
            // …and nothing there turns the switch's own true off.
            defaults.set(true, forKey: key)
            #expect(reads(), "\(old) true, the switch's own true")
            let olds: [(note: String, value: Any)] = [("false", false), ("NO", "NO")]
            for (note, value) in olds {
                defaults.set(value, forKey: old)
                #expect(reads(), "\(old) holding \(note)")
            }
            defaults.removeObject(forKey: old)
            #expect(reads(), "\(old) absent")
            put(true, in: arguments, as: old)
            #expect(defaults.object(forKey: old) as? Bool == true, "vacuity: the search list sees \(old)'s argument")
            #expect(reads(), "a launch argument under \(old) changes nothing")
            defaults.removeObject(forKey: key)
            #expect(!reads(), "and \(old) never turns it on")
            put(nil, in: arguments, as: old)
        }
        // Both retired keys true at once: still off.
        for old in retired { defaults.set(true, forKey: old) }
        #expect(!reads(), "both retired keys true, the switch's own unset")
        for old in retired { defaults.removeObject(forKey: old) }

        // Damaged values under the switch's key, the search list reading the
        // same: off. A 1 is the Bool it bridges to.
        let damaged: [(note: String, value: Any)] = [
            ("YES", "YES"), ("true", "true"), ("2", 2), ("-1", -1), ("1.5", 1.5), ("data", Data([1])),
            ("a date", Date(timeIntervalSince1970: 1_800_000_000)), ("[true]", [true]), ("[on: true]", ["on": true]),
            ("0", 0), ("false", false),
        ]
        for (note, value) in damaged {
            defaults.set(value, forKey: key)
            #expect(defaults.persistentDomain(forName: suite)?[key] != nil, "vacuity: \(note) is stored")
            #expect(!reads(), "\(note) reads off")
        }
        defaults.set(1, forKey: key)
        #expect(reads(), "a 1 reads on")
        defaults.removeObject(forKey: key)
        #expect(!reads())
    }

    /// F4 replies: the Replies switch reads on only when the app's OWN
    /// persistent domain holds a Bool `true` and the defaults search list
    /// agrees — the controller's own reader (`stored`), on an isolated
    /// suite, replaying the approvals switch's rows: a `true` only elsewhere
    /// (a launch argument, another persistent domain, a registered default)
    /// reads off; an outranking `false` vetoes; anything but a Bool `true`
    /// (or a 1, which bridges to it) reads off. It reads off as written only
    /// when neither place reads a `true`. The two switches' keys do not
    /// reach each other.
    @Test func theRepliesSwitchReadsOnOnlyFromTheAppsOwnDomain() {
        withSuite { defaults, suite in
            let outside = ScratchDefaults()
            let other: String = outside.suite
            let key: String = DefaultsKey.remoteApprovalsRepliesEnabled
            let arguments: String = UserDefaults.argumentDomain
            let registration: String = UserDefaults.registrationDomain
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func on() -> Bool { RepliesController.stored(defaults, domain: suite).readsOn }
            func off() -> Bool { RepliesController.stored(defaults, domain: suite).readsOff }
            defer {
                place(nil, in: arguments)
                place(nil, in: registration)
                defaults.removeSuite(named: other)
                outside.discard()
            }
            #expect(!on() && off(), "unset")

            // A true only elsewhere: not on, and not off as written.
            place(true, in: arguments)
            #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the argument")
            #expect(!on() && !off(), "a launch argument never turns it on")
            place(nil, in: arguments)
            outside.set(true, forKey: key)
            defaults.addSuite(named: other)
            #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the other domain")
            #expect(!on() && !off(), "another persistent domain never turns it on")
            defaults.removeSuite(named: other)
            place(true, in: registration)
            #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the registered default")
            #expect(!on() && !off(), "a registered default never turns it on")
            place(nil, in: registration)

            // The app's own true: on, unless a value that outranks it
            // disagrees; and then not off as written either.
            defaults.set(true, forKey: key)
            #expect(on() && !off())
            for value in [false, "YES"] as [Any] {
                place(value, in: arguments)
                #expect(!on() && !off(), "an outranking value but a Bool true vetoes it")
            }
            place(nil, in: arguments)
            #expect(!RepliesController.stored(defaults, domain: "").readsOn, "no bundle identifier, no domain: off")

            // Only a Bool true, or the 1 that bridges to it.
            for value in ["YES", "true", 2, -1, 1.5, Data([1]), Date(timeIntervalSince1970: 1_800_000_000), [true], 0, false] as [Any] {
                defaults.set(value, forKey: key)
                #expect(defaults.persistentDomain(forName: suite)?[key] != nil, "vacuity: \(value) is stored")
                #expect(!on() && off(), "\(value) reads off")
            }
            defaults.set(1, forKey: key)
            #expect(on() && !off(), "a 1 reads on")
            defaults.removeObject(forKey: key)

            // The approvals switch and this one never read each other.
            defaults.set(true, forKey: DefaultsKey.remoteApprovalsAnswersEnabled)
            #expect(!on() && off() && RemoteApprovalsController.storedToggle(defaults, domain: suite))
            defaults.set(false, forKey: DefaultsKey.remoteApprovalsAnswersEnabled)
            defaults.set(true, forKey: key)
            #expect(on() && !RemoteApprovalsController.storedToggle(defaults, domain: suite))
        }
    }

    /// #394: the line that says NapCat turned Replies off is read from the
    /// app's OWN persistent domain alone — the controller's one reader
    /// (`storedNote`), on an isolated suite: each of the three codes names
    /// its line there and is gone once removed; a code only in the argument
    /// domain, only as a registered default, or only in another persistent
    /// domain on the search list is nothing stored; and any other value
    /// names no line and stays where it is.
    @Test func theKeptRepliesLineIsReadFromTheAppsOwnDomainOnly() {
        withSuite { defaults, suite in
            let outside = ScratchDefaults()
            let other: String = outside.suite
            let key: String = DefaultsKey.remoteApprovalsRepliesOffNote
            let arguments: String = UserDefaults.argumentDomain
            let registration: String = UserDefaults.registrationDomain
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func kept() -> StoredRepliesNote { RepliesController.storedNote(defaults, domain: suite) }
            func searched() -> String? { defaults.object(forKey: key) as? String }
            defer {
                place(nil, in: arguments)
                place(nil, in: registration)
                defaults.removeSuite(named: other)
                outside.discard()
            }
            #expect(kept().isGone && kept().note == nil, "unset")
            for note in RepliesNote.allCases {
                defaults.set(note.rawValue, forKey: key)
                #expect(kept().note == note && !kept().isGone, "\(note), as stored")
            }
            #expect(RepliesController.storedNote(defaults, domain: "").isGone, "no domain name: nothing")
            defaults.removeObject(forKey: key)
            #expect(kept().isGone, "removed")

            place("command", in: arguments)
            #expect(searched() == "command", "vacuity: the search list sees the argument")
            #expect(kept().isGone && kept().note == nil, "a launch argument is nothing stored")
            place(nil, in: arguments)
            place("command", in: registration)
            #expect(searched() == "command", "vacuity: the search list sees the registered default")
            #expect(kept().isGone && kept().note == nil, "a registered default is nothing stored")
            place(nil, in: registration)
            outside.set("command", forKey: key)
            defaults.addSuite(named: other)
            #expect(searched() == "command", "vacuity: the search list sees the other domain")
            #expect(kept().isGone && kept().note == nil, "another persistent domain is nothing stored")
            defaults.removeSuite(named: other)

            for value in RepliesPolicyTests.noNotes {
                defaults.set(value, forKey: key)
                #expect(kept().note == nil && !kept().isGone, "\(value) names no line")
                #expect(defaults.persistentDomain(forName: suite)?[key] != nil, "\(value) stays where it is")
            }
        }
    }

    /// #303: the prompt lifetime is read from the app's OWN persistent
    /// domain alone — the toggle factory's own reader
    /// (`storedPromptLifetime`), on an isolated suite. A choice stored there
    /// reads as itself; unset or text reads as 30 minutes; a choice only
    /// elsewhere in the search list — a launch argument, a registered
    /// default, another persistent domain (standing in for the global one,
    /// which no test writes) — is never read; and with no domain name
    /// nothing is.
    @Test func thePromptLifetimeIsReadFromTheAppsOwnDomainOnly() {
        withSuite { defaults, suite in
            let outside = ScratchDefaults()
            let other: String = outside.suite
            let key: String = DefaultsKey.remoteApprovalsPromptLifetimeSeconds
            let arguments: String = UserDefaults.argumentDomain
            let registration: String = UserDefaults.registrationDomain
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func reads() -> Int { RemoteApprovalsController.storedPromptLifetime(defaults, domain: suite) }
            defer {
                place(nil, in: arguments)
                place(nil, in: registration)
                defaults.removeSuite(named: other)
                outside.discard()
            }
            #expect(key == "remoteApprovalsPromptLifetimeSeconds")
            #expect(reads() == 1_800, "unset")
            defaults.set(600, forKey: key)
            #expect(reads() == 600, "the app's own choice")
            defaults.set("600", forKey: key)
            #expect(reads() == 1_800, "text")
            defaults.removeObject(forKey: key)

            // A choice only elsewhere: never read.
            place(600, in: arguments)
            #expect(defaults.object(forKey: key) as? Int == 600, "vacuity: the search list sees the argument")
            #expect(reads() == 1_800, "a launch argument never sets it")
            place(nil, in: arguments)
            place(600, in: registration)
            #expect(defaults.object(forKey: key) as? Int == 600, "vacuity: the search list sees the registered default")
            #expect(reads() == 1_800, "a registered default never sets it")
            place(nil, in: registration)
            outside.set(600, forKey: key)
            defaults.addSuite(named: other)
            #expect(defaults.object(forKey: key) as? Int == 600, "vacuity: the search list sees the other domain")
            #expect(reads() == 1_800, "another persistent domain never sets it")
            defaults.removeSuite(named: other)

            defaults.set(600, forKey: key)
            #expect(RemoteApprovalsController.storedPromptLifetime(defaults, domain: "") == 1_800,
                    "no bundle identifier, no domain: 30 minutes")
        }
    }

    /// #312: the remembered prompts are read from the app's OWN persistent
    /// domain alone — the toggle factory's own reader
    /// (`storedRememberedPrompts`), on an isolated suite: what is stored
    /// there comes back as stored; the same value only in the argument
    /// domain, only as a registered default, or only in another persistent
    /// domain on the search list reads as nothing; and with no domain name
    /// nothing is read.
    @Test func theRememberedPromptsAreReadFromTheAppsOwnDomainOnly() {
        withSuite { defaults, suite in
            let outside = ScratchDefaults()
            let other: String = outside.suite
            let key: String = DefaultsKey.remoteApprovalsRememberedPrompts
            let arguments: String = UserDefaults.argumentDomain
            let registration: String = UserDefaults.registrationDomain
            let value: [String: Int] = [String(repeating: "ab", count: 16): 1_800_000_600]
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func reads() -> [String: Int]? {
                RemoteApprovalsController.storedRememberedPrompts(defaults, domain: suite) as? [String: Int]
            }
            func searched() -> [String: Int]? { defaults.object(forKey: key) as? [String: Int] }
            defer {
                place(nil, in: arguments)
                place(nil, in: registration)
                defaults.removeSuite(named: other)
                outside.discard()
            }
            #expect(key == "remoteApprovalsRememberedPrompts")
            #expect(RemoteApprovalsController.storedRememberedPrompts(defaults, domain: suite) == nil, "unset")
            defaults.set(value, forKey: key)
            #expect(reads() == value, "the app's own value, as stored")
            defaults.removeObject(forKey: key)

            // The same value only elsewhere: never read.
            place(value, in: arguments)
            #expect(searched() == value, "vacuity: the search list sees the argument")
            #expect(reads() == nil, "a launch argument names nothing")
            place(nil, in: arguments)
            place(value, in: registration)
            #expect(searched() == value, "vacuity: the search list sees the registered default")
            #expect(reads() == nil, "a registered default names nothing")
            place(nil, in: registration)
            outside.set(value, forKey: key)
            defaults.addSuite(named: other)
            #expect(searched() == value, "vacuity: the search list sees the other domain")
            #expect(reads() == nil, "another persistent domain names nothing")
            defaults.removeSuite(named: other)

            defaults.set(value, forKey: key)
            #expect(RemoteApprovalsController.storedRememberedPrompts(defaults, domain: "") == nil, "no domain name: nothing")
        }
    }

    /// #388: the remembered reply record names are read from the app's OWN
    /// persistent domain alone — the Replies factory's own reader
    /// (`storedRecordNames`), on an isolated suite: what is stored there
    /// comes back as stored; the same value only in the argument domain,
    /// only as a registered default, or only in another persistent domain
    /// on the search list names nothing; and with no domain name nothing is
    /// read.
    @Test func theRememberedReplyNamesAreReadFromTheAppsOwnDomainOnly() {
        withSuite { defaults, suite in
            let outside = ScratchDefaults()
            let other: String = outside.suite
            let key: String = DefaultsKey.remoteApprovalsRememberedReplies
            let arguments: String = UserDefaults.argumentDomain
            let registration: String = UserDefaults.registrationDomain
            let value: [String] = [String(repeating: "0a", count: 16)]
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func named() -> [String] {
                ReplyRecordNames.reading(RepliesController.storedRecordNames(defaults, domain: suite)).named.map(\.hex)
            }
            func searched() -> [String]? { defaults.object(forKey: key) as? [String] }
            defer {
                place(nil, in: arguments)
                place(nil, in: registration)
                defaults.removeSuite(named: other)
                outside.discard()
            }
            #expect(key == "remoteApprovalsRememberedReplies")
            #expect(RepliesController.storedRecordNames(defaults, domain: suite) == nil, "unset")
            defaults.set(value, forKey: key)
            #expect(named() == value, "the app's own value, as stored")
            defaults.removeObject(forKey: key)

            place(value, in: arguments)
            #expect(searched() == value, "vacuity: the search list sees the argument")
            #expect(named().isEmpty, "a launch argument names nothing")
            place(nil, in: arguments)
            place(value, in: registration)
            #expect(searched() == value, "vacuity: the search list sees the registered default")
            #expect(named().isEmpty, "a registered default names nothing")
            place(nil, in: registration)
            outside.set(value, forKey: key)
            defaults.addSuite(named: other)
            #expect(searched() == value, "vacuity: the search list sees the other domain")
            #expect(named().isEmpty, "another persistent domain names nothing")
            defaults.removeSuite(named: other)

            defaults.set(value, forKey: key)
            #expect(RepliesController.storedRecordNames(defaults, domain: "") == nil, "no domain name: nothing")
        }
    }

    /// Stop remote control: the flag reads stopped from the app's own
    /// domain or from anywhere on the search list (a launch argument, a
    /// registered default: volatile, and removed again), failing closed;
    /// only nothing, or a Bool false, reads clear (a number does not, a
    /// fresh 0 or 1 included); the handler's write lands in the app's own
    /// domain and reads back.
    @Test func theStopFlagReadsStoppedFromEitherDomain() {
        withSuite { defaults, suite in
            let key: String = DefaultsKey.remoteControlStopped
            func place(_ value: Any?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            defer {
                place(nil, in: UserDefaults.argumentDomain)
                place(nil, in: UserDefaults.registrationDomain)
            }
            #expect(!RemoteStopGate.storedFlag(defaults, domain: suite), "nothing anywhere: clear")
            defaults.set(false, forKey: key)
            #expect(!RemoteStopGate.storedFlag(defaults, domain: suite), "a Bool false: clear")
            // 2, not 0, over the false: a write of an equal value is skipped.
            defaults.set(2, forKey: key)
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "a number: stopped")
            defaults.set("no", forKey: key)
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "text: stopped")
            for number in [0, 1] {
                defaults.removeObject(forKey: key)
                defaults.set(number, forKey: key)
                let stored = defaults.persistentDomain(forName: suite)?[key] as? NSNumber
                #expect(stored.map { CFGetTypeID($0) != CFBooleanGetTypeID() && $0.intValue == number } == true,
                        "vacuity: a fresh integer \(number), stored as a number, not a Bool")
                #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "a fresh integer \(number): stopped")
            }
            defaults.removeObject(forKey: key)
            place(true, in: UserDefaults.registrationDomain)
            #expect(defaults.object(forKey: key) as? Bool == true, "vacuity: the search list sees the registered default")
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "a value below the app's domain: stopped")
            #expect(defaults.persistentDomain(forName: suite)?[key] == nil, "and nothing written")
            place(nil, in: UserDefaults.registrationDomain)
            place(true, in: UserDefaults.argumentDomain)
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "a launch argument: stopped")
            place(nil, in: UserDefaults.argumentDomain)
            #expect(!RemoteStopGate.storedFlag(defaults, domain: suite))
            #expect(RemoteStopGate.persistStop(defaults, domain: suite))
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "written: stopped")
            // F4 replies: the Replies switch must read off as well.
            let replies: String = DefaultsKey.remoteApprovalsRepliesEnabled
            var arguments: [String: Any] = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments[replies] = true
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            #expect(!RemoteStopGate.persistStop(defaults, domain: suite), "the Replies switch still reads on")
            #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "and the flag is written all the same")
            arguments[replies] = nil
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            #expect(RemoteStopGate.persistStop(defaults, domain: suite))
        }
    }

    /// Fresh isolated defaults per test, kept in the test process.
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        withSuite { defaults, _ in body(defaults) }
    }

    /// `withDefaults`, also handing over the suite's name: the app's own
    /// domain, for the topic's move (#285).
    private func withSuite(_ body: (UserDefaults, String) -> Void) {
        let defaults = ScratchDefaults()
        defer { defaults.discard() }
        body(defaults, defaults.suite)
    }

    /// `body` over a real suite, for what a test asks of the preferences
    /// themselves; any other test uses `ScratchDefaults`. Its name is a path
    /// in a temporary folder of its own, so its file lies there and never in
    /// ~/Library/Preferences, and goes with the folder.
    private func withRealSuite(_ body: (UserDefaults, String) throws -> Void) rethrows {
        let folder: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("napcat-real-suite-\(UUID().uuidString)")
        let suite: String = folder.appendingPathComponent("suite").path
        let defaults: UserDefaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        try body(defaults, suite)
    }

    /// The order the rows above rest on, asked of the preferences themselves
    /// and of `ScratchDefaults` alike: a launch argument is read first, then
    /// the suite's own value, then another suite's on the search list, then a
    /// registered one; and the suite's own domain holds its own value alone.
    /// The preferences keep one set of arguments and of registered values for
    /// the whole process: only this test's key is added to them, and removed
    /// again.
    @Test func theSearchListIsReadInOneOrderByBoth() {
        let key: String = "searchOrder.\(UUID().uuidString)"
        func ask(_ defaults: UserDefaults, _ suite: String, _ outside: UserDefaults, _ other: String, _ whose: String) {
            func place(_ value: String?, in domain: String) {
                var contents: [String: Any] = defaults.volatileDomain(forName: domain)
                contents[key] = value
                defaults.setVolatileDomain(contents, forName: domain)
            }
            func searched() -> String? { defaults.object(forKey: key) as? String }
            func listed() -> String? { defaults.dictionaryRepresentation()[key] as? String }
            func own() -> String? { defaults.persistentDomain(forName: suite)?[key] as? String }
            defer {
                place(nil, in: UserDefaults.argumentDomain)
                place(nil, in: UserDefaults.registrationDomain)
                defaults.removeSuite(named: other)
            }
            #expect(searched() == nil && listed() == nil, "\(whose): unset")
            place("registered", in: UserDefaults.registrationDomain)
            #expect(searched() == "registered" && listed() == "registered", "\(whose): a registered value")
            outside.set("another's", forKey: key)
            defaults.addSuite(named: other)
            #expect(searched() == "another's" && listed() == "another's", "\(whose): another suite's comes before it")
            #expect(own() == nil, "\(whose): neither is the suite's own")
            defaults.set("own", forKey: key)
            #expect(searched() == "own" && listed() == "own", "\(whose): the suite's own comes before both")
            place("argument", in: UserDefaults.argumentDomain)
            #expect(searched() == "argument" && listed() == "argument", "\(whose): a launch argument comes first")
            #expect(own() == "own", "\(whose): and is not the suite's own")
            place(nil, in: UserDefaults.argumentDomain)
            #expect(searched() == "own", "\(whose): the argument gone")
        }
        withRealSuite { defaults, suite in
            withRealSuite { outside, other in ask(defaults, suite, outside, other, "the preferences") }
        }
        withSuite { defaults, suite in
            withSuite { outside, other in ask(defaults, suite, outside, other, "ScratchDefaults") }
        }
    }

    /// The flush the app calls (`synchronize()`), over a write the
    /// preferences have just been given: it answers true, and the suite's
    /// file holds the value, in the suite's own folder.
    @Test func aFlushOfAFreshWriteAnswersTrueAndTheFileHoldsIt() throws {
        try withRealSuite { defaults, suite in
            defaults.set("kept", forKey: "flushed")
            #expect(defaults.synchronize(), "the flush answers true")
            let file: Data = try Data(contentsOf: URL(fileURLWithPath: suite + ".plist"))
            let values = try PropertyListSerialization.propertyList(from: file, format: nil) as? [String: String]
            #expect(values == ["flushed": "kept"])
        }
    }

    /// Adapter disconnected → setLimit/setEnabled evaluations emit no writes;
    /// this stays a pure persistence test.
    private func makeLimiter(_ defaults: UserDefaults) -> ChargeLimiter {
        ChargeLimiter(
            power: DebugPowerSimulator(batteryPercent: 80, adapterConnected: false),
            isAppleSilicon: true,
            defaults: defaults
        )
    }

    @Test func limitDefaultsTo90WhenUnset() {
        withDefaults { defaults in
            #expect(makeLimiter(defaults).limit == 90)
            #expect(defaults.object(forKey: DefaultsKey.limit) == nil,
                    "the default is computed, not eagerly written")
        }
    }

    @Test func limitRoundTripsAcrossInstances() {
        withDefaults { defaults in
            makeLimiter(defaults).setLimit(75)
            #expect(defaults.integer(forKey: DefaultsKey.limit) == 75)
            // A second limiter on the same defaults = app relaunch.
            #expect(makeLimiter(defaults).limit == 75)
        }
    }

    @Test func limitClampsOnWrite() {
        withDefaults { defaults in
            let limiter = makeLimiter(defaults)
            limiter.setLimit(45)
            #expect(limiter.limit == 50)
            #expect(defaults.integer(forKey: DefaultsKey.limit) == 50)
            limiter.setLimit(105)
            #expect(limiter.limit == 100)
            #expect(defaults.integer(forKey: DefaultsKey.limit) == 100)
        }
    }

    @Test func outOfRangeOrJunkStoredLimitReadsBackSane() {
        withDefaults { defaults in
            // e.g. hand-edited plist or a future migration bug.
            defaults.set(30, forKey: DefaultsKey.limit)
            #expect(makeLimiter(defaults).limit == 50, "stored below range clamps up")
            defaults.set(250, forKey: DefaultsKey.limit)
            #expect(makeLimiter(defaults).limit == 100, "stored above range clamps down")
            defaults.set("junk", forKey: DefaultsKey.limit)
            #expect(makeLimiter(defaults).limit == 90, "non-integer falls back to the default")
        }
    }

    // MARK: - Track B / B2 (lid-close alert)

    /// Unset defaults must read as "off, no topic, public server, never
    /// primed" — the feature never auto-arms.
    @Test func lidGuardDefaultsToDisarmed() {
        withLidGuardHarness { harness in
            #expect(!harness.controller.isEnabled)
            #expect(harness.controller.storedTopic == "")
            #expect(harness.controller.storedServer == LidGuardTuning.defaultNtfyServer)
            #expect(harness.controller.storedDestination == nil)
            #expect(harness.controller.primedAt == 0)
            #expect(harness.controller.armingState == .off)
            #expect(!harness.controller.isObservingSleep)
            for key in [DefaultsKey.lidGuardEnabled, RetiredDefaultsKey.lidGuardNtfyTopic,
                        DefaultsKey.lidGuardNtfyServer, DefaultsKey.lidGuardPrimedAt] {
                #expect(harness.defaults.object(forKey: key) == nil, "defaults are computed, not eagerly written")
            }
            #expect(harness.topicStore.storedValue == nil, "nor is anything written to the keychain")
            #expect(harness.topicStore.writeCount == 0 && harness.topicStore.deleteCount == 0)
        }
    }

    @Test func lidGuardSettingsRoundTripAcrossInstances() {
        let defaults = ScratchDefaults()
        defer { defaults.discard() }
        // One "keychain" across both instances, as on a real relaunch.
        let keychain = FakeTopicStore()

        let first = LidGuardHarness(defaults: defaults, sender: RecordingMessageSender(), topicStore: keychain)
        first.controller.setEnabled(true)
        first.controller.setServer("  https://ntfy.example.com/  ")
        first.controller.setTopic("  napcat-lid-8f3k2p  ")
        first.controller.sendTestMessage()
        #expect(first.controller.armingState == .armed)

        // A second controller on the same defaults + keychain = an app relaunch.
        let second = LidGuardHarness(defaults: defaults, sender: RecordingMessageSender(), topicStore: keychain)
        #expect(second.controller.isEnabled)
        #expect(second.controller.storedTopic == "napcat-lid-8f3k2p", "stored trimmed, not raw")
        #expect(keychain.storedValue == "napcat-lid-8f3k2p", "the topic persists in the keychain…")
        #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == nil, "…and never in defaults")
        #expect(second.controller.storedServer == "https://ntfy.example.com", "stored normalized")
        #expect(second.controller.primedAt == first.controller.primedAt)
        #expect(second.controller.armingState == .armed)
    }

    /// Hand-edited or corrupted values must read back safely and leave the
    /// feature inert rather than crashing or half-arming.
    @Test func junkLidGuardValuesReadBackSane() {
        // A keychain item that is not text reads as no topic…
        let unreadable = FakeTopicStore()
        unreadable.setReadAnswer(.failed(status: errSecDecode))
        withLidGuardHarness(topicStore: unreadable) { harness in
            harness.defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
            #expect(harness.controller.storedTopic == "", "an unreadable item reads as no topic")
            #expect(harness.controller.armingState == .needsTopic)
        }
        // …and a hand-edited, unusable one never arms.
        withLidGuardHarness(topicStore: FakeTopicStore("has/slash")) { harness in
            harness.defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
            harness.defaults.set(harness.clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
            #expect(harness.controller.armingState == .needsTopic, "an unusable topic never arms")
        }
        withLidGuardHarness(topicStore: FakeTopicStore("napcat-lid-8f3k2p")) { harness in
            let controller = harness.controller
            harness.defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
            harness.defaults.set([1, 2], forKey: DefaultsKey.lidGuardNtfyServer)
            #expect(controller.storedServer == LidGuardTuning.defaultNtfyServer,
                    "a non-string server falls back to the public instance")

            harness.defaults.set("http://insecure.example.com", forKey: DefaultsKey.lidGuardNtfyServer)
            #expect(controller.armingState == .needsTopic, "an unusable server never arms")

            harness.defaults.removeObject(forKey: DefaultsKey.lidGuardNtfyServer)
            harness.defaults.set("junk", forKey: DefaultsKey.lidGuardPrimedAt)
            #expect(controller.primedAt == 0)
            #expect(controller.armingState == .needsTestSend)

            harness.defaults.set(1_700_000_000.0, forKey: DefaultsKey.lidGuardPrimedAt)
            #expect(controller.armingState == .armed)
        }
    }

    // MARK: - Issue #103: the topic's one-time move into the keychain

    /// Thread-safe append-only log for store observers.
    private final class LockedLog: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func append(_ entry: String) {
            lock.lock()
            items.append(entry)
            lock.unlock()
        }
        var entries: [String] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    /// A lid guard built on `defaults` + `store`, whose own domain is
    /// `domain` — what a launch does.
    private func launch(_ defaults: UserDefaults, _ domain: String, _ store: FakeTopicStore) -> LidGuardController {
        LidGuardHarness(defaults: defaults, domain: domain, sender: RecordingMessageSender(), topicStore: store).controller
    }

    /// The order is write → verified read-back → delete: the plaintext key is
    /// still there while the keychain is written AND while it is read back,
    /// and gone only afterwards. The verified value is the session's topic —
    /// no second read.
    @Test func aPlaintextTopicMovesToTheKeychainThenTheKeyIsDeleted() {
        withSuite { defaults, suite in
            defaults.set("napcat-legacy-4k8q2z", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            defaults.set(1_700_000_000.0, forKey: DefaultsKey.lidGuardPrimedAt)
            let store = FakeTopicStore()
            let seen = LockedLog()
            store.setObserver { operation in
                let present = defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) != nil
                seen.append("\(operation):\(present ? "key present" : "key gone")")
            }

            let controller = launch(defaults, suite, store)
            #expect(seen.entries == ["write:key present", "read:key present"],
                    "the key must outlive the write AND the verifying read")
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == nil, "then it is deleted")
            #expect(store.storedValue == "napcat-legacy-4k8q2z")
            #expect(store.readCount == 1, "the verifying read doubles as the startup read")
            #expect(controller.storedTopic == "napcat-legacy-4k8q2z")
            #expect(controller.primedAt == 1_700_000_000, "the same topic, so it stays primed")

            // The next launch finds nothing to move and just reads.
            let next = FakeTopicStore("napcat-legacy-4k8q2z")
            #expect(launch(defaults, suite, next).storedTopic == "napcat-legacy-4k8q2z")
            #expect(next.readCount == 1 && next.writeCount == 0 && next.deleteCount == 0)
        }
    }

    /// A refused write keeps the plaintext key (the topic is never lost),
    /// still serves as this session's topic so the alerts keep working, and
    /// is retried at the next launch — where it then moves.
    @Test func aRefusedWriteKeepsTheKeyAndTheNextLaunchRetries() {
        withSuite { defaults, suite in
            defaults.set("napcat-legacy-4k8q2z", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            let store = FakeTopicStore()
            store.setFailWrites(true)

            #expect(TopicKeychainMigration.run(defaults: defaults, domain: suite, store: store) == .kept("napcat-legacy-4k8q2z"))
            #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-legacy-4k8q2z")
            #expect(store.storedValue == nil)
            #expect(store.readCount == 0, "no read-back after a refused write")
            #expect(launch(defaults, suite, store).storedTopic == "napcat-legacy-4k8q2z", "this session still has its topic")
            #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-legacy-4k8q2z")

            // The unconditional retired-key sweep never takes it either.
            DefaultsMigration.removeRetiredKeys(in: defaults)
            #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-legacy-4k8q2z")

            store.setFailWrites(false)
            #expect(launch(defaults, suite, store).storedTopic == "napcat-legacy-4k8q2z")
            #expect(store.storedValue == "napcat-legacy-4k8q2z")
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == nil, "moved on the retry")
        }
    }

    /// A write that "succeeds" but does not read back identically — or not
    /// at all — is not trusted: the key stays.
    @Test func anUnverifiedWriteKeepsTheKey() {
        for answer in [TopicStoreRead.found("napcat-something-else"), .notFound, .failed(status: errSecUserCanceled)] {
            withSuite { defaults, suite in
                defaults.set("napcat-legacy-4k8q2z", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
                let store = FakeTopicStore()
                store.setReadAnswer(answer)
                #expect(TopicKeychainMigration.run(defaults: defaults, domain: suite, store: store) == .kept("napcat-legacy-4k8q2z"),
                        "read-back \(answer)")
                #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-legacy-4k8q2z")
            }
        }
    }

    /// The plaintext value is the newest one the user saved (only an older
    /// NapCat writes it), so it replaces an older keychain item; an empty one
    /// — a cleared topic — deletes the item, verified gone before the key is.
    @Test func theLegacyValueWinsOverAnOlderKeychainItem() {
        withSuite { defaults, suite in
            defaults.set("napcat-newer-9d3k1m", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            let store = FakeTopicStore("napcat-older-2b7x5c")
            #expect(launch(defaults, suite, store).storedTopic == "napcat-newer-9d3k1m")
            #expect(store.storedValue == "napcat-newer-9d3k1m")
        }
        withSuite { defaults, suite in
            defaults.set("", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            let store = FakeTopicStore("napcat-older-2b7x5c")
            #expect(TopicKeychainMigration.run(defaults: defaults, domain: suite, store: store) == .moved(""))
            #expect(store.storedValue == nil && store.deleteCount == 1 && store.writeCount == 0)
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == nil)

            defaults.set("", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            store.replaceValue("napcat-older-2b7x5c")
            store.setFailDeletes(true)
            #expect(TopicKeychainMigration.run(defaults: defaults, domain: suite, store: store) == .kept(""))
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) != nil, "a refused delete keeps the key")
        }
    }

    /// A non-string value under the key never was a usable topic (it read as
    /// none): it is deleted without touching the keychain, and the session's
    /// topic is whatever the keychain holds.
    @Test func aNonStringLegacyValueIsDiscarded() {
        withSuite { defaults, suite in
            defaults.set([1, 2], forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            let store = FakeTopicStore("napcat-kept-6h1v8n")
            #expect(launch(defaults, suite, store).storedTopic == "napcat-kept-6h1v8n")
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == nil)
            #expect(store.writeCount == 0 && store.deleteCount == 0 && store.readCount == 1)
        }
    }

    /// #285: the move reads the app's own domain, not the search list, but
    /// reads a value as the search list's text read did before: a number
    /// (or a Bool, which is one) moves as its text, as it always has.
    @Test func aNumberLegacyValueMovesAsTheTextItAlwaysReadAs() {
        let values: [(stored: Any, text: String)] = [(4_217, "4217"), (true, "1")]
        for value in values {
            withSuite { defaults, suite in
                defaults.set(value.stored, forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
                #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == value.text, "vacuity")
                let store = FakeTopicStore()
                #expect(TopicKeychainMigration.run(defaults: defaults, domain: suite, store: store) == .moved(value.text))
                #expect(store.storedValue == value.text)
            }
        }
    }

    /// #285: an old key set only as a per-host value of the app's domain
    /// (`defaults -currentHost`; here written through CFPreferences for the
    /// test's own suite) is in the search list but not the app's own
    /// persistent domain: no launch moves it, the item is untouched, and the
    /// topic is the item's, as with no old key. The per-host value is
    /// removed again afterwards. Only the preferences have per-host values,
    /// so the suite is a real one; under a path for a name they keep such a
    /// value in this process alone, and no file of it.
    @Test func aPerHostCopyIsNeverMoved() {
        withRealSuite { _, suite in
            let key: CFString = RetiredDefaultsKey.lidGuardNtfyTopic as CFString
            let host: CFString = suite as CFString
            CFPreferencesSetValue(key, "alerts-planted-5r8t1y" as CFString, host,
                                  kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            _ = CFPreferencesSynchronize(host, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            defer {
                CFPreferencesSetValue(key, nil, host, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
                _ = CFPreferencesSynchronize(host, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            }
            for _ in 0..<2 {
                let launched = UserDefaults(suiteName: suite)!
                #expect(launched.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "alerts-planted-5r8t1y",
                        "vacuity: the search list sees the per-host copy")
                let store = FakeTopicStore("alerts-older-2b7x5c")
                let controller = launch(launched, suite, store)
                #expect(store.writeCount == 0 && store.deleteCount == 0 && store.readCount == 1, "nothing is moved")
                #expect(store.storedValue == "alerts-older-2b7x5c")
                #expect(controller.storedTopic == "alerts-older-2b7x5c")
                #expect(controller.approvalSecrets == ["alerts-older-2b7x5c"], "the gate: as with no old key")
                #expect(TopicKeychainMigration.retireLegacyKey(defaults: launched, domain: suite), "not NapCat's copy")
            }
            #expect(CFPreferencesCopyValue(key, host, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) != nil,
                    "the per-host copy is never deleted")
        }
    }

    /// An item the keychain will not return (Deny on the Allow dialog, a
    /// locked keychain) starts the session with no topic — and nothing about
    /// it is rewritten: saving the editor's (empty) prefill unchanged must not
    /// delete the item the user could not read this time.
    @Test func anUnreadableItemIsNeverDeletedOrRewritten() {
        withSuite { defaults, suite in
            let store = FakeTopicStore("napcat-real-3n6p9w")
            store.setReadAnswer(.failed(status: errSecUserCanceled))
            let controller = launch(defaults, suite, store)
            #expect(controller.storedTopic == "")
            #expect(controller.setTopic("") == .empty)
            #expect(store.storedValue == "napcat-real-3n6p9w")
            #expect(store.writeCount == 0 && store.deleteCount == 0)
        }
    }

    /// The ordering, made structural: the retired topic key is NOT in the
    /// unconditional sweep (which runs first at launch), it is deleted only
    /// by the migration — after the verified write — and (#262) by its
    /// retire step, which binds and writes out nothing it reads and which
    /// the save path calls only once the keychain has accepted a save or a
    /// clear; and no live code can read it as a
    /// setting, so a stray value under it can only ever be moved into the
    /// keychain, never used from the plist. (#285) Both read only the app's
    /// own persistent domain, named by the bundle identifier, never the
    /// search list; the move counts as done — and its log line says the
    /// plaintext copy was deleted — only once that copy is checked gone.
    @Test func theRetiredTopicKeyIsDeletedOnlyByTheVerifiedMoveOrAnAcceptedSave() throws {
        #expect(!RetiredDefaultsKey.all.contains(RetiredDefaultsKey.lidGuardNtfyTopic))
        withDefaults { defaults in
            for key in RetiredDefaultsKey.all { defaults.set("x", forKey: key) }
            defaults.set("napcat-legacy-4k8q2z", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == RetiredDefaultsKey.all)
            #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-legacy-4k8q2z",
                    "the sweep must never delete the not-yet-moved topic")
        }

        let sources = try LidGuardStructureTests.swiftSources()
        for (name, text) in sources where text.contains("RetiredDefaultsKey.lidGuardNtfyTopic") || text.contains("\"lidGuardNtfyTopic\"") {
            #expect(name == "DefaultsKeys.swift", "\(name) reads the retired plaintext topic key")
        }
        let keys = try #require(sources.first { $0.name == "DefaultsKeys.swift" }).text
        let migration = try #require(LidGuardStructureTests.memberRange(
            "static func run(defaults: UserDefaults, domain: String, store: TopicStore)", in: keys))
        let body = keys[migration]
        #expect(body.components(separatedBy: "defaults.removeObject(forKey: key)").count - 1 == 2,
                "the migration deletes the key in two places only: junk, and after the verified move")
        let write = try #require(body.range(of: "store.write(legacy)"))
        let verify = try #require(body.range(of: "store.read() =="))
        let delete = try #require(body.range(of: "defaults.removeObject(forKey: key)\n"
            + "        guard defaults.persistentDomain(forName: domain)?[key] == nil else { return .kept(legacy) }\n"
            + "        return .moved(legacy)"))
        #expect(write.lowerBound < verify.lowerBound && verify.lowerBound < delete.lowerBound,
                "write, then verify, then delete — checked gone before it counts as moved")
        // #285: the move reads the app's own domain, and only it.
        #expect(body.components(separatedBy: "guard let stored = defaults.persistentDomain(forName: domain)?[key] "
            + "else { return .nothingToMove }").count - 1 == 1, "the old key is read from the app's own domain")
        #expect(body.components(separatedBy: "persistentDomain(forName:").count - 1 == 2
                && body.components(separatedBy: "persistentDomain(forName: domain)?[key]").count - 1 == 2,
                "every read is of the app's own domain")
        for searched in ["object(forKey:", "string(forKey:", "dictionaryRepresentation(", "value(forKey:"] {
            #expect(!body.contains(searched), "the move reads the search list: \(searched)")
        }

        // #285: the app hands the lid guard its own domain's name, once.
        let lidGuard = try #require(sources.first { $0.name == "LidGuardController.swift" }).text
        let factory = try #require(LidGuardStructureTests.memberRange("static func makeIfEnabled(", in: lidGuard))
        let ownDomain = "domain: Bundle.main.bundleIdentifier ?? \"\","
        #expect(lidGuard[factory].components(separatedBy: ownDomain).count - 1 == 1
                && lidGuard.components(separatedBy: "Bundle.main").count - 1 == 1, "the factory names the app's own domain")
        // … and the startup read logs the moved-and-deleted line once, in
        // the moved case only: no code runs between the two.
        let moved = "Self.logger.notice(\"startup: moved the ntfy setting into the keychain and deleted the plaintext copy\")"
        #expect(lidGuard.components(separatedBy: moved).count - 1 == 1, "one moved-and-deleted line")
        let startup = try #require(LidGuardStructureTests.memberRange("private static func startupTopic(", in: lidGuard))
        let startupBody = String(lidGuard[startup])
        let movedCase = try #require(startupBody.range(of: "case .moved(let value):"))
        let movedLine = try #require(startupBody.range(of: moved))
        #expect(movedCase.upperBound <= movedLine.lowerBound
                && startupBody[movedCase.upperBound..<movedLine.lowerBound].allSatisfy(\.isWhitespace),
                "the moved-and-deleted line is logged in the moved case alone")

        // #262: the retire step removes the key once, only when it is set,
        // answers with a fresh check that it is gone, and binds and writes
        // out nothing read from the store (`retireStepFailures`) …
        let retireFailures = Self.retireStepFailures(try Self.retireStepSources())
        #expect(retireFailures.isEmpty, "\(retireFailures)")
        // … and runs in one place: the save path, after the keychain
        // accepted the save (past the refused branch).
        for (name, text) in sources where text.contains("retireLegacyKey(") {
            #expect(name == "DefaultsKeys.swift" || name == "LidGuardController.swift",
                    "\(name) retires the plaintext topic key")
        }
        let controller = try #require(sources.first { $0.name == "LidGuardController.swift" }).text
        #expect(controller.components(separatedBy: "retireLegacyKey(").count - 1 == 1, "called once")
        let commit = try #require(LidGuardStructureTests.memberRange("private func commitTopic(", in: controller))
        let commitBody = String(controller[commit])
        let refused = try #require(LidGuardStructureTests.memberRange("guard saved else {", in: commitBody))
        let call = try #require(commitBody.range(of: "TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: domain)"))
        #expect(refused.upperBound <= call.lowerBound, "retired only once the keychain accepted the save")
    }

    /// Where the retire step is (#262), by repo path, enclosing type and
    /// member.
    static let retireStep: (path: String, type: String?, member: String) =
        ("Sources/NapCat/DefaultsKeys.swift", "enum TopicKeychainMigration",
         "static func retireLegacyKey(defaults: UserDefaults, domain: String) -> Bool")

    /// The file the retire step is in, by repo path, comment-stripped.
    static func retireStepSources() throws -> [String: String] {
        let url = LidGuardStructureTests.repoRoot().appendingPathComponent(retireStep.path)
        return [retireStep.path: LidGuardStructureTests.codeOnly(try String(contentsOf: url, encoding: .utf8))]
    }

    /// The retire step's rules over `sources` (repo path → comment-stripped
    /// text): it checks only whether the key is set in the app's own
    /// persistent domain (#285), removes it once, and its last line answers
    /// with a fresh check of that domain that it is gone — three uses of the
    /// key in all, and no read of the search list or of another domain. It
    /// binds no name but the key's, so nothing read from the store is ever
    /// held, and calls nothing that writes out (a log call, a print, a dump,
    /// a check's message). Fails closed: a step that is not found is a
    /// failure.
    static func retireStepFailures(_ sources: [String: String]) -> [String] {
        let place = "\(retireStep.path) '\(retireStep.member)'"
        guard let body = LidGuardStructureTests.memberText(retireStep, in: sources) else {
            return ["\(place) not found — this lock would be vacuous"]
        }
        let ownCopy = "defaults.persistentDomain(forName: domain)?[key]"
        let presence = "guard \(ownCopy) != nil else { return true }"
        let answer = "return \(ownCopy) == nil"
        let keyName = "let key = RetiredDefaultsKey.lidGuardNtfyTopic"
        let scalars = Array(body.unicodeScalars)
        var lines: [String] = [""]
        for scalar in scalars {
            if scalar == "\n" { lines.append("") } else { lines[lines.count - 1].unicodeScalars.append(scalar) }
        }
        lines = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var failures: [String] = []
        if !lines.contains(presence) { failures.append("\(place): no presence guard '\(presence)'") }
        if body.components(separatedBy: "defaults.removeObject(forKey: key)").count - 1 != 1 {
            failures.append("\(place): the key is not removed exactly once")
        }
        if body.components(separatedBy: "forKey:").count - 1 != 1
            || body.components(separatedBy: "persistentDomain(").count - 1 != 2
            || body.components(separatedBy: ownCopy).count - 1 != 2 {
            failures.append("\(place): the key is used other than set? remove, gone? in the app's own domain")
        }
        // The last line is the closing brace; the one before it the answer.
        if lines.dropLast().last != answer { failures.append("\(place): the answer is not '\(answer)'") }
        let kinds = LidGuardStructureTests.lexemes(scalars)
        for binder in LidGuardStructureTests.codeIdentifiers(scalars, kinds) where binder.name == "let" || binder.name == "var" {
            let line = lines[scalars[..<binder.start].filter { $0 == "\n" }.count]
            if line != keyName {
                failures.append("\(place): binds a value besides the key's name — nothing read from the store may be held: \(line)")
            }
        }
        let calls: [String] = LidGuardStructureTests.logCalls(in: body).map(\.text) + LidGuardStructureTests.outputCalls(in: body)
        for call in calls {
            failures.append("\(place): writes out: \(call.prefix { $0 != "\n" })")
        }
        return failures
    }

    /// Canaries for the retire step's rules, each written into a copy of the
    /// real source: the step binding what is left after the removal and
    /// logging it, a print of a fresh read, a read of the whole domain bound,
    /// a different answer, a second removal and a dropped presence guard are
    /// each caught by the rule that targets them, and so (#285) are the
    /// presence check or the answer read through the search list, and the
    /// presence check read from another domain; a step that is not found
    /// fails the lock closed.
    @Test func theRetireStepLockCatchesMutants() throws {
        let sources = try Self.retireStepSources()
        try #require(Self.retireStepFailures(sources).isEmpty, "canary baseline must be clean")
        let path = Self.retireStep.path
        let answer = "        return defaults.persistentDomain(forName: domain)?[key] == nil\n"
        let presence = "        guard defaults.persistentDomain(forName: domain)?[key] != nil else { return true }\n"
        let searchedPresence = "        guard defaults.object(forKey: key) != nil else { return true }\n"
        let searchedAnswer = "        return defaults.object(forKey: key) == nil\n"
        let globalPresence = presence.replacingOccurrences(of: "forName: domain", with: "forName: UserDefaults.globalDomain")
        let leftoverLogged: String = "        let left = defaults.object(forKey: key)\n"
            + "        Self.logger.error(\"retire: \\(String(describing: left), privacy: .public)\")\n"
            + "        return left == nil\n"
        let freshReadPrinted: String = "        print(defaults.string(forKey: key) ?? \"\")\n" + answer
        let domainBound: String = "        let all = defaults.dictionaryRepresentation()\n        _ = all\n" + answer
        let mutants: [(name: String, target: String, replacement: String, expected: [String])] = [
            ("the leftover bound and logged", answer, leftoverLogged,
             ["the answer is not", "binds a value", "writes out"]),
            ("a print of a fresh read", answer, freshReadPrinted, ["writes out", "the key is used other than"]),
            ("a read of the whole domain bound", answer, domainBound, ["binds a value"]),
            ("a different answer", answer, "        return true\n", ["the answer is not"]),
            ("a second removal", presence, presence + "        defaults.removeObject(forKey: key)\n",
             ["not removed exactly once"]),
            ("the presence guard dropped", presence, "", ["no presence guard"]),
            ("the presence read through the search list", presence, searchedPresence,
             ["no presence guard", "the key is used other than"]),
            ("the answer read through the search list", answer, searchedAnswer,
             ["the answer is not", "the key is used other than"]),
            ("the presence read from another domain", presence, globalPresence,
             ["no presence guard", "the key is used other than"]),
            ("the step renamed", "static func retireLegacyKey(", "static func retirePlaintextKey(", ["not found"]),
        ]
        for mutant in mutants {
            let original = try #require(sources[path])
            var planted = sources
            planted[path] = original.replacingOccurrences(of: mutant.target, with: mutant.replacement)
            #expect(planted[path] != original, "canary setup '\(mutant.name)': target text must exist")
            let failures = Self.retireStepFailures(planted)
            for marker in mutant.expected {
                #expect(failures.contains { $0.contains(marker) },
                        "canary '\(mutant.name)' was NOT caught by the '\(marker)' rule: \(failures)")
            }
        }
    }

    /// #262: the retire step. No key: nothing is removed (no removal is even
    /// tried) and the key reads as gone. A set key — a string, an empty one,
    /// or junk — is removed and reads as gone. (#285) A key only another
    /// domain in the search list sets (here a second suite) is not the
    /// app's: no removal is tried and the answer is that it is gone; with
    /// the app's own copy too, that copy alone is removed, and the answer is
    /// that it is gone. A removal that does not take answers false. The
    /// value is never read.
    @Test func retiringThePlaintextTopicRemovesOnlyASetKeyAndSaysWhetherItIsGone() {
        let defaults = RemovalRecordingScratchDefaults()
        let outside = ScratchDefaults()
        let suite: String = defaults.suite
        let other: String = outside.suite
        let key: String = RetiredDefaultsKey.lidGuardNtfyTopic
        defer {
            defaults.removeSuite(named: other)
            outside.discard()
            defaults.discard()
        }
        #expect(TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: suite))
        #expect(defaults.removals(of: key) == 0, "no key: no removal is tried")

        let values: [Any] = ["alerts-kept-4k8q2z", "", [1, 2]]
        for value in values {
            defaults.set(value, forKey: key)
            #expect(TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: suite))
            #expect(defaults.object(forKey: key) == nil)
        }
        #expect(defaults.removals(of: key) == 3)

        outside.set("alerts-planted-5r8t1y", forKey: key)
        defaults.addSuite(named: other)
        #expect(defaults.object(forKey: key) != nil, "vacuity: the search list sees the other copy")
        #expect(TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: suite), "not the app's copy")
        #expect(defaults.removals(of: key) == 3, "so no removal is tried")

        defaults.set("alerts-kept-4k8q2z", forKey: key)
        #expect(TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: suite), "the app's own copy is gone")
        #expect(defaults.persistentDomain(forName: suite)?[key] == nil, "removed from the app's own domain")
        #expect(outside.persistentDomain(forName: other)?[key] as? String == "alerts-planted-5r8t1y", "the other copy is left")
        #expect(defaults.removals(of: key) == 4)

        defaults.set("alerts-kept-4k8q2z", forKey: key)
        defaults.refuseRemovals(true)
        #expect(!TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: suite), "a removal that did not take")
        defaults.refuseRemovals(false)
        #expect(defaults.removals(of: key) == 5)
    }

    /// Launch order (NapCatApp): the unconditional retired-key sweep, then
    /// the crash-failsafe reconciliation, THEN the lid guard — whose
    /// construction moves and reads the topic, the only keychain access at
    /// launch (it can wait on the Allow dialog, so it must not delay the
    /// failsafe). The real store is handed in there and nowhere else.
    @Test func theKeychainMoveRunsAfterTheSweepAndTheFailsafeReconciliation() throws {
        let sources = try LidGuardStructureTests.swiftSources()
        let app = try #require(sources.first { $0.name == "NapCatApp.swift" }).text
        let realStore = "KeychainTopicStore." + "login" + "Keychain"
        let sweep = try #require(app.range(of: "DefaultsMigration.removeRetiredKeys(in: defaults)"))
        let reconcile = try #require(app.range(of: "        reconcileAtLaunch()\n"))
        let lidGuard = try #require(app.range(of: "LidGuardController.makeIfEnabled("))
        let handOff = try #require(app.range(of: "topicStore: \(realStore)\n"))
        #expect(sweep.lowerBound < reconcile.lowerBound && reconcile.lowerBound < lidGuard.lowerBound
                && lidGuard.lowerBound < handOff.lowerBound)
        for (name, text) in sources where text.contains(realStore) {
            #expect(name == "NapCatApp.swift" || name == "KeychainTopicStore.swift",
                    "\(name) uses the real keychain store — only the app wiring may")
        }
        #expect(app.components(separatedBy: realStore).count - 1 == 1, "handed in exactly once")
    }

    // MARK: - Retired keys (one-time startup migration)

    /// `lidGuardRecipient` held the user's own phone number / Apple ID before
    /// the B4 ntfy swap. Nothing reads it any more, but a retired key does not
    /// leave the preferences plist on its own — so startup deletes it. The
    /// VALUE is never read or logged; the migration reports key NAMES only,
    /// which is what makes it testable at all.
    @Test func theRetiredRecipientKeyIsDeletedAtStartup() {
        withDefaults { defaults in
            // An obviously invented stand-in — no real address is involved.
            defaults.set("+15550000000", forKey: RetiredDefaultsKey.lidGuardRecipient)
            defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
            defaults.set("napcat-lid-8f3k2p", forKey: RetiredDefaultsKey.lidGuardNtfyTopic)

            #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == ["lidGuardRecipient"])
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardRecipient) == nil)
            // Live settings are untouched — and so is the not-yet-moved topic.
            #expect(defaults.bool(forKey: DefaultsKey.lidGuardEnabled))
            #expect(defaults.string(forKey: RetiredDefaultsKey.lidGuardNtfyTopic) == "napcat-lid-8f3k2p")
        }
    }

    /// Design freeze (2026-10-18): the curation-only `menuPanelStyle` picker
    /// is retired — the panel is one fixed layout and nothing reads the key —
    /// so a plist that still holds it ("a", "c", or a stale "b") is cleaned up
    /// at startup, in the same run as every other retired key. #316: so is
    /// the remote approvals switch's key from before it could send, and
    /// (#326) its key from before an answer could reach a dialog. The
    /// switch's own key is left as it is, and nothing is carried over into
    /// it: with only a retired key on, the switch reads off.
    @Test func theRetiredKeysAreDeletedAtStartup() {
        withSuite { defaults, suite in
            defaults.set("c", forKey: RetiredDefaultsKey.menuPanelStyle)
            defaults.set("+15550000000", forKey: RetiredDefaultsKey.lidGuardRecipient)
            defaults.set(75, forKey: DefaultsKey.limit)

            #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == ["lidGuardRecipient", "menuPanelStyle"],
                    "every retired key, in `RetiredDefaultsKey.all` order")
            #expect(defaults.object(forKey: RetiredDefaultsKey.menuPanelStyle) == nil)
            #expect(defaults.object(forKey: RetiredDefaultsKey.lidGuardRecipient) == nil)
            #expect(defaults.integer(forKey: DefaultsKey.limit) == 75, "live settings are untouched")

            defaults.set("b", forKey: RetiredDefaultsKey.menuPanelStyle)
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == ["menuPanelStyle"], "alone, too")
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults).isEmpty, "a second run is a no-op")

            // The switch's old keys and its own key all on: the old ones go,
            // the switch still reads on.
            let old: String = RetiredDefaultsKey.remoteApprovalsEnabled
            let sending: String = RetiredDefaultsKey.remoteApprovalsSendingEnabled
            let key: String = DefaultsKey.remoteApprovalsAnswersEnabled
            defaults.set("+15550000000", forKey: RetiredDefaultsKey.lidGuardRecipient)
            defaults.set("c", forKey: RetiredDefaultsKey.menuPanelStyle)
            defaults.set(true, forKey: old)
            defaults.set(true, forKey: sending)
            defaults.set(true, forKey: key)
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == ["lidGuardRecipient", "menuPanelStyle", old, sending],
                    "every retired key, in `RetiredDefaultsKey.all` order")
            #expect(defaults.persistentDomain(forName: suite)?[old] == nil && defaults.object(forKey: old) == nil)
            #expect(defaults.persistentDomain(forName: suite)?[sending] == nil && defaults.object(forKey: sending) == nil)
            #expect(RemoteApprovalsController.storedToggle(defaults, domain: suite), "the switch's own on is untouched")

            // Only an old key on: nothing is carried over, the switch reads off.
            for retired in [old, sending] {
                defaults.removeObject(forKey: key)
                defaults.set(true, forKey: retired)
                #expect(DefaultsMigration.removeRetiredKeys(in: defaults) == [retired])
                #expect(defaults.persistentDomain(forName: suite)?[key] == nil, "nothing is written to the switch's key (\(retired))")
                #expect(!RemoteApprovalsController.storedToggle(defaults, domain: suite), "the switch reads off (\(retired))")
                #expect(DefaultsMigration.removeRetiredKeys(in: defaults).isEmpty, "a second run is a no-op (\(retired))")
            }
        }
    }

    /// Idempotent: the ordinary case (nothing retired stored) removes nothing
    /// and reports nothing, so the migration is silent on every later launch.
    @Test func theRetiredKeyMigrationIsIdempotentAndSilentWhenThereIsNothingToDo() {
        withDefaults { defaults in
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults).isEmpty)
            defaults.set("+15550000000", forKey: RetiredDefaultsKey.lidGuardRecipient)
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults).count == 1)
            #expect(DefaultsMigration.removeRetiredKeys(in: defaults).isEmpty, "a second run is a no-op")
        }
    }

    /// The retired key strings are locked (a typo would leave the real one in
    /// place forever) and must never collide with a LIVE key — the migration
    /// deletes what it lists.
    @Test func retiredKeyStringsAreLockedAndDisjointFromTheLiveSet() throws {
        #expect(RetiredDefaultsKey.lidGuardRecipient == "lidGuardRecipient")
        #expect(RetiredDefaultsKey.menuPanelStyle == "menuPanelStyle")
        #expect(RetiredDefaultsKey.lidGuardNtfyTopic == "lidGuardNtfyTopic")
        #expect(RetiredDefaultsKey.remoteApprovalsEnabled == "remoteApprovalsEnabled")
        #expect(RetiredDefaultsKey.remoteApprovalsSendingEnabled == "remoteApprovalsSendingEnabled")
        #expect(RetiredDefaultsKey.all == ["lidGuardRecipient", "menuPanelStyle", "remoteApprovalsEnabled", "remoteApprovalsSendingEnabled"])
        let live = [DefaultsKey.limit, DefaultsKey.limitEnabled, DefaultsKey.stayAwakeIntent,
                    DefaultsKey.heatWarningAcknowledged, DefaultsKey.debugBattery,
                    DefaultsKey.lidGuardEnabled,
                    DefaultsKey.lidGuardNtfyServer, DefaultsKey.lidGuardPrimedAt,
                    DefaultsKey.claudeFinishAlertEnabled, DefaultsKey.finishAlertMinimumRunSeconds,
                    DefaultsKey.alertProjectNamesEnabled,   // AMENDED (#420, deliberate): joined (was: without it)
                    DefaultsKey.phoneTransportEnabled, DefaultsKey.settingsSelectedPane,
                    DefaultsKey.remoteApprovalsAnswersEnabled]
        for key in RetiredDefaultsKey.all + [RetiredDefaultsKey.lidGuardNtfyTopic] {
            #expect(!live.contains(key), "'\(key)' is still in use — it must not be deleted at startup")
        }

        // …and the migration is actually wired into launch (it cannot be
        // exercised headlessly: running the delegate would build the real app).
        let app = try String(
            contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent("NapCatApp.swift"),
            encoding: .utf8
        )
        #expect(app.contains("DefaultsMigration.removeRetiredKeys(in: defaults)"),
                "the startup migration must run in applicationDidFinishLaunching")
    }

    /// Uninstalling must take the settings with it: `lidGuardNtfyTopic` is a
    /// BEARER CREDENTIAL (ntfy has no accounts — whoever knows the topic can
    /// read and post to that feed), so leaving it in the preferences plist
    /// after an uninstall leaves a live credential behind.
    ///
    /// Text lint only: `scripts/uninstall.sh` is USER-RUN with sudo and is
    /// never executed by the test suite.
    @Test func theUninstallerDeletesTheStoredSettingsWithoutPrintingThem() throws {
        let script = try String(
            contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent("scripts/uninstall.sh"),
            encoding: .utf8
        )
        #expect(script.contains("DEFAULTS_DOMAIN=\"com.muratalkan.napcat\""))
        #expect(script.contains("defaults delete \"$DEFAULTS_DOMAIN\""),
                "the uninstaller must delete NapCat's settings, topic included")
        // …and it must never PRINT them: every defaults invocation is silenced.
        for line in script.split(separator: "\n") where line.contains("/usr/bin/defaults ") {
            #expect(line.contains(">/dev/null"),
                    "a defaults invocation must not print stored values: \(line)")
        }
    }

    @Test func limitEnabledDefaultsFalseAndRoundTrips() {
        withDefaults { defaults in
            let limiter = makeLimiter(defaults)
            #expect(!limiter.enabled)
            limiter.setEnabled(true)
            #expect(defaults.bool(forKey: DefaultsKey.limitEnabled))
            #expect(makeLimiter(defaults).enabled, "survives a relaunch")
            limiter.setEnabled(false)
            #expect(!makeLimiter(defaults).enabled)
        }
    }
}
