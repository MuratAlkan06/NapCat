import Foundation

/// UserDefaults keys (PLAN.md §11) — the complete set; nothing else is
/// persisted. Launch-at-login is deliberately NOT stored here: SMAppService
/// is the source of truth and is queried live (P5 decision).
enum DefaultsKey {
    /// The user's last stay-awake action through the app. NEVER used to
    /// auto-enable at launch — only to detect that a previous session ended
    /// without a clean disable, so launch reconciliation can revert (ADR §6).
    static let stayAwakeIntent = "stayAwakeIntent"
    /// One-time heat-risk warning acknowledged.
    static let heatWarningAcknowledged = "heatWarningAcknowledged"
    /// Charge limit percent (Int, 50–100 step 5, default 90; 100 = uncapped).
    static let limit = "limit"
    /// Whether the charge-limit feature is enabled.
    static let limitEnabled = "limitEnabled"
    /// Read ONCE at startup (ADR §8): true swaps the entire power interface
    /// for DebugPowerSimulator — restart the app to change modes.
    static let debugBattery = "debugBattery"

    // MARK: Track B / B2 — lid-close alert (the ONLY keys the lid-guard feature
    // adds; cooldown, budgets, and marker paths are code constants, not
    // settings). Track C below shares the topic / server / primed-at keys.

    /// Whether the lid-close alert feature is switched on. Armed additionally
    /// requires a usable ntfy topic AND a successful test send. The topic
    /// itself is NOT a defaults key any more: it is a bearer credential, so
    /// it lives in the keychain (`KeychainItemName.ntfyTopic`, issue #103) —
    /// its old key is in `RetiredDefaultsKey`.
    static let lidGuardEnabled = "lidGuardEnabled"
    /// The ntfy server origin (https only). Unset reads back as
    /// `LidGuardTuning.defaultNtfyServer` — the public instance.
    static let lidGuardNtfyServer = "lidGuardNtfyServer"
    /// Unix epoch seconds of the last SUCCESSFUL config-time test send; 0 =
    /// never primed. Priming is what proves the topic is really subscribed on
    /// the user's phone, so the first message on it is never the lid-close one.
    static let lidGuardPrimedAt = "lidGuardPrimedAt"

    // MARK: Track C — Claude finish alert

    /// Whether the Claude session alerts (finish + waiting buzz) are switched
    /// on (Bool, default false). The finish alert reuses the lid-guard topic /
    /// server / primed-at — one ntfy destination, one priming test send — so
    /// this toggle, the run floor and the switch for project names below are
    /// the only keys it adds; every other tunable is a code constant, not a
    /// setting.
    static let claudeFinishAlertEnabled = "claudeFinishAlertEnabled"
    /// The session alerts' run floor in seconds (Int, issue #34): a run
    /// shorter than this never alerts — neither a finish nor a waiting buzz.
    /// Unset reads as `FinishAlertTuning.minimumRunSeconds` (60); a stored 0
    /// is "Immediately" (`FinishAlertTuning.immediatelySeconds`, issue #242:
    /// no floor) and is kept as it is; any other stored value is CLAMPED to
    /// `FinishAlertTuning.minimumRunSecondsRange` (30–600) on read, and a
    /// non-integer one reads as the default
    /// (`FinishAlertPolicy.minimumRunSeconds(stored:)`). Nothing rewrites a
    /// stored value. Read live at every marker diff, so a change applies
    /// without a restart.
    static let finishAlertMinimumRunSeconds = "finishAlertMinimumRunSeconds"
    /// Project names in alerts (Bool, default false): whether a session alert
    /// may name its project. Read live at each read of a name and at each
    /// send; the busy hook is told by a flag file that follows this key
    /// (`LidGuardController.syncProjectNamesFlag`) and decides nothing.
    static let alertProjectNamesEnabled = "alertProjectNamesEnabled"

    // MARK: F3 stage 1 — phone transport

    /// Whether alerts go to the NapCat iPhone app FIRST — one record in the
    /// owner's private CloudKit database — with ntfy as the fallback (Bool,
    /// default false). It only takes effect in a build entitled for iCloud
    /// (ad-hoc `make` builds are not) with an available iCloud account; OFF —
    /// or unentitled — every alert takes exactly the ntfy path it took before
    /// the key existed. It adds no destination of its own: the ntfy topic /
    /// server / priming above still arm the alerts.
    static let phoneTransportEnabled = "phoneTransportEnabled"

    // MARK: Panel 2.0 slice W — the Settings window

    /// The Settings pane the window last showed (String, a `SettingsPane`
    /// raw value), so it reopens there — across launches too. Written only
    /// when the user picks a pane; unset, unknown, or a pane this wiring does
    /// not show reads as the first pane (`SettingsPane.restored`). UI state
    /// only: nothing else reads it.
    static let settingsSelectedPane = "settingsSelectedPane"

    // MARK: Issue #111 — the update check (the only keys it adds; the 24 h
    // interval, the host and the cap are code constants)

    /// Whether opening the menu or the Settings window may check for a new
    /// release at most once a day (Bool). Unset reads as ON; a non-Bool value
    /// reads as OFF (`UpdateCadence.autoEnabled`). The "Check for Updates…"
    /// button works either way.
    static let updateCheckAutoEnabled = "updateCheckAutoEnabled"
    /// Epoch seconds when the last check STARTED (Double) — written for
    /// failed checks too, so the 24 h cadence holds offline as well.
    static let updateCheckLastAttempt = "updateCheckLastAttempt"
    /// The latest release's tag (String, `vX.Y.Z`) from the last successful
    /// check, as its validated numbers render it. Re-validated against the
    /// running version at every read: once the app is upgraded to it (or
    /// past), it no longer counts as an update.
    static let updateCheckLatestTag = "updateCheckLatestTag"

    // MARK: F4 — the remote approvals switch (#326; its one key)

    /// The Mac's remote-approvals switch (Bool, default false), since a
    /// verified answer from the paired iPhone can reach a listed command's
    /// dialog through the channel server (#326). Only a stored `true`
    /// (or a 1, which bridges to it) reads as on
    /// (`RemoteApprovalsPolicy.enabled(stored:searched:)`); anything else
    /// reads as off. Turning it off is the kill switch. On, NapCat listens
    /// for wired sessions' permission prompts; nothing is forwarded unless
    /// forwarding is armed, which needs this switch, a paired iPhone and a
    /// live record path, read as each prompt opens (#316). The iPhone's own
    /// switch tells the Mac nothing. The keys the switch used before are
    /// retired (`RetiredDefaultsKey`): a switch-on stored under either is
    /// never read.
    static let remoteApprovalsAnswersEnabled = "remoteApprovalsAnswersEnabled"

    // MARK: F4 slice S-PAIR-C1 — the pairing ceremony (the only key it adds;
    // the paired key itself is a keychain item, `KeychainItemName.pairedPhone`)

    /// The NAME of the pairing record a live ceremony expects (a SHA-256
    /// derived from its nonce — never the nonce), kept from the moment the
    /// code shows until the record is deleted, so a ceremony NapCat never
    /// ended (a quit or a crash mid-pairing) is cleaned up at the next
    /// launch. Absent while no ceremony is live.
    static let pairingRecordToDelete = "pairingRecordToDelete"

    // MARK: F4 — the prompt lifetime (#303; the only key it adds)

    /// How long a prompt sent to the iPhone stays answerable there, in
    /// seconds (Int): one of `RemoteApprovalsPolicy.promptLifetimeChoices`
    /// (5, 10, 15, 30, 45 or 60 minutes). Read from the app's own persistent
    /// domain alone (`RemoteApprovalsController.storedPromptLifetime`),
    /// never through the search list; unset, or holding anything that is
    /// not one of the six, it reads as 30 minutes. Each prompt takes the
    /// lifetime in force as it opens and keeps it.
    static let remoteApprovalsPromptLifetimeSeconds = "remoteApprovalsPromptLifetimeSeconds"

    // MARK: Locking when the lid closes (the only key it adds)

    /// Whether closing the lid locks the Mac while Stay Awake is on (Bool).
    /// Unset reads as ON, and so does a stored value that is not a Bool: it
    /// fails toward locking, unlike `updateCheckAutoEnabled`; a stored false
    /// (or 0) reads as OFF (`LidLockPolicy.enabled(stored:)`). The default
    /// is computed, never written. Read live at every lid close.
    static let lidCloseLockEnabled = "lidCloseLockEnabled"

    // MARK: F4 — the remembered prompts (#312; the only key it adds)

    /// The prompts whose remote-approval records NapCat may have saved
    /// (a dictionary): each prompt's ID, as its record is named, and the end
    /// its record states, in whole seconds since 1970 — prompt IDs and times
    /// only. Written whole, by one keyed write, before a record is saved and
    /// as each prompt is let go; at launch the two records of each prompt it
    /// names are deleted. Read from the app's own persistent domain alone
    /// (`RemoteApprovalsController.storedRememberedPrompts`), never through
    /// the search list; anything else there, or a value of any other shape,
    /// names nothing (`RememberedPromptList.reading`).
    static let remoteApprovalsRememberedPrompts = "remoteApprovalsRememberedPrompts"

    // MARK: F4 — the outstanding-Unpair record's second copy (#268; the only
    // key it adds)

    /// The outstanding-Unpair record's second copy (String): the record's
    /// own two lines, as its file holds them — a digest of the stored item
    /// or `unknown`, no secret. Written with the file before the keychain is
    /// asked to delete the key, and removed with it. Read from the app's own
    /// persistent domain alone, never through the search list; a value of
    /// any other shape there is a copy that names no item, and it holds
    /// whatever key is stored. Either copy alone holds the key.
    static let remoteApprovalsUnpairOutstanding = "remoteApprovalsUnpairOutstanding"

    // MARK: F4 — Stop remote control (the only key it adds)

    /// Whether a remote stop is in force on this Mac (Bool): written true,
    /// with the remote-approvals switch off, the moment a stop record is
    /// found, and read back (`RemoteStopGate`). Read at launch from the
    /// app's own persistent domain and through the search list, failing
    /// closed: anything but absent or a Bool false, in either, reads as
    /// stopped. While it reads stopped, remote approvals stay off whatever
    /// the switch's key holds; only the owner's switch-on at the Mac clears
    /// it, once the Mac has confirmed the stop record is gone.
    static let remoteControlStopped = "remoteControlStopped"

    // MARK: F4 — Replies (the three keys they add)

    /// Whether Replies are switched on (Bool, default false): written by the
    /// Replies switch in Settings › Claude, off by an Unpair and by what
    /// turns Replies off by itself, and read back each time. Read from the
    /// app's own persistent domain and through the search list, on only when
    /// both hold a Bool true (`RepliesController.stored`).
    static let remoteApprovalsRepliesEnabled = "remoteApprovalsRepliesEnabled"

    /// Which of the three fixed lines says that NapCat turned Replies off by
    /// itself (String): one of three closed codes (`RepliesNote`), with
    /// nothing of a session or a reply. Written with the stored off, and
    /// removed by the owner's switch-on at this Mac once the store confirms
    /// it, each read back. Read from the app's own persistent domain alone
    /// (`RepliesController.storedNote`), never through the search list; a
    /// value of any other spelling or shape names no line.
    static let remoteApprovalsRepliesOffNote = "remoteApprovalsRepliesOffNote"

    /// The slots whose reply records are still to be deleted from iCloud
    /// (a list of slot IDs, oldest first): no time, no text, no code. A value
    /// of any other shape names nothing (`ReplyRecordNames.reading`). Read on
    /// one line from the app's own persistent domain alone, and written on
    /// one, both in the Replies wiring.
    static let remoteApprovalsRememberedReplies = "remoteApprovalsRememberedReplies"
}

/// Keys NapCat used to write and no longer does. They are listed here — rather
/// than forgotten — because a retired key does not disappear from the
/// preferences plist on its own: it sits there until something deletes it.
enum RetiredDefaultsKey {
    /// B2's iMessage recipient (the user's own phone number or Apple ID — PII).
    /// Retired by the B4 ntfy channel swap, which replaced it with
    /// `lidGuardNtfyTopic` + `lidGuardNtfyServer`. There is no migration of the
    /// VALUE (a phone number is not a topic); it is simply deleted.
    static let lidGuardRecipient = "lidGuardRecipient"

    /// The menu-panel layout variant picker ("a" / "c"), a CURATION-ONLY
    /// scaffold of the 2026-10-18 redesign. Retired at the design freeze the
    /// same day (the user kept A "Quiet Rows"; the panel is now one fixed
    /// layout and nothing reads this key). Not sensitive — deleted only so a
    /// dead key does not linger in the plist.
    static let menuPanelStyle = "menuPanelStyle"

    /// The ntfy topic's plaintext home until issue #103 (audit F-2) moved it
    /// to the keychain. Retired — nothing reads it as a setting any more —
    /// but deliberately NOT in `all`: its value is the user's only copy of
    /// the topic until the move has succeeded, so an unconditional startup
    /// delete could lose it. `TopicKeychainMigration` is the one place that
    /// deletes it, and only once the keychain holds the user's latest
    /// choice: after a verified move, or after a save or a clear the
    /// keychain accepted. It reads and deletes only the copy in the app's
    /// own persistent domain (#285).
    static let lidGuardNtfyTopic = "lidGuardNtfyTopic"

    /// The remote approvals switch's key before the switch could send
    /// listed prompts to the paired iPhone. Retired by #316: nothing reads
    /// it, and it is deleted at launch with the others in `all`, its value
    /// never read. Not sensitive.
    static let remoteApprovalsEnabled = "remoteApprovalsEnabled"

    /// The remote approvals switch's key while it could send listed prompts
    /// to the paired iPhone but no answer could reach a dialog. Retired by
    /// #326: nothing reads it, and it is deleted at launch with the
    /// others in `all`, its value never read. Not sensitive.
    static let remoteApprovalsSendingEnabled = "remoteApprovalsSendingEnabled"

    /// Everything `DefaultsMigration.removeRetiredKeys` deletes outright.
    /// Never add `lidGuardNtfyTopic` here (lint-locked in PersistenceTests).
    static let all = [lidGuardRecipient, menuPanelStyle, remoteApprovalsEnabled, remoteApprovalsSendingEnabled]
}

/// One-time startup cleanup of retired keys (PLAN.md §11).
enum DefaultsMigration {
    /// Deletes every key in `RetiredDefaultsKey.all` that is still present.
    /// Idempotent — a second run finds nothing and removes nothing. It never
    /// touches `RetiredDefaultsKey.lidGuardNtfyTopic` (not in `all`), so it
    /// is safe to run before the topic's keychain move — it does, first thing
    /// at launch.
    ///
    /// The values are NEVER read, compared, or logged: this runs in-process
    /// under the user's own identity purely to stop a retired identifier from
    /// lingering in the plist. The return value carries key NAMES only, so the
    /// migration can be unit-tested (and its log line counted) without any
    /// value ever being touched.
    @discardableResult
    static func removeRetiredKeys(in defaults: UserDefaults) -> [String] {
        var removed: [String] = []
        for key in RetiredDefaultsKey.all where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
            removed.append(key)
        }
        return removed
    }
}

/// Issue #103 (audit F-2): moves the ntfy topic out of plaintext UserDefaults
/// into the keychain. Runs once per launch, inside the lid guard's
/// construction (`LidGuardController.startupTopic`), after the retired-key
/// cleanup and the crash-failsafe reconciliation.
///
/// ORDER: write to the keychain → read it back and compare → only then
/// delete the defaults key, and check it is gone. Any failure keeps the
/// key, so the next launch retries and the topic is never lost. A value
/// found under the key is always the newest one the user saved there (an
/// older NapCat build writes nothing else, and a topic saved or cleared in
/// this build retires the key: `retireLegacyKey`), so it replaces whatever
/// the keychain holds; an empty one — a topic the user cleared — deletes the
/// item.
///
/// ONLY the app's own persistent domain is read (#285; `domain` is its
/// name: the bundle identifier in the app, the suite's name in a test),
/// never the defaults search list. That is where NapCat wrote the key and
/// the one domain its deletes reach. A copy set anywhere else — a launch
/// argument, a per-host setting, the global domain, a managed setting,
/// another suite in the search list — is not NapCat's: it is never moved
/// into the keychain, never retried and never deleted.
///
/// The value is never logged; outcomes carry it only so the caller can use
/// it as this session's topic.
enum TopicKeychainMigration {
    enum Outcome: Equatable, Sendable {
        /// No legacy key in the app's own domain — every launch after the
        /// first.
        case nothingToMove
        /// Written, read back identical, key deleted and checked gone from
        /// the app's own domain. Carries the verified value: that read-back
        /// IS the startup read.
        case moved(String)
        /// The key held neither text nor a number (a hand edit that already
        /// read as "no topic"): there is nothing to move, so it is just
        /// deleted.
        case discardedJunk
        /// The write failed, the read-back differed, or the key was still
        /// set after its delete: the key is KEPT and the move is retried at
        /// the next launch. Carries the legacy value so the alerts keep
        /// working this session.
        case kept(String)
    }

    static func run(defaults: UserDefaults, domain: String, store: TopicStore) -> Outcome {
        let key = RetiredDefaultsKey.lidGuardNtfyTopic
        guard let stored = defaults.persistentDomain(forName: domain)?[key] else { return .nothingToMove }
        // As `string(forKey:)` read it before #285: text, or a number as text.
        guard let legacy = (stored as? String) ?? (stored as? NSNumber)?.stringValue else {
            defaults.removeObject(forKey: key)
            return .discardedJunk
        }
        // 1. Write (a cleared topic is a delete) …
        guard legacy.isEmpty ? store.delete() : store.write(legacy) else { return .kept(legacy) }
        // 2. … verify by reading it back …
        guard store.read() == (legacy.isEmpty ? .notFound : .found(legacy)) else { return .kept(legacy) }
        // 3. … and only then delete the plaintext copy, checked gone.
        defaults.removeObject(forKey: key)
        guard defaults.persistentDomain(forName: domain)?[key] == nil else { return .kept(legacy) }
        return .moved(legacy)
    }

    /// Issue #262: retires the plaintext copy a launch could not move, once
    /// the user has saved or cleared a topic and the keychain accepted it
    /// (`LidGuardController.commitTopic` calls it then, and only then: a
    /// refused save keeps the key, as a refused move does). Without it the
    /// next launch would move that older value over the user's choice.
    ///
    /// Like the move, it looks only at the app's own persistent domain
    /// (`domain`, #285): a copy set anywhere else is not NapCat's, and the
    /// move ignores it too. The value is never bound — only whether the key
    /// is set is checked. The answer is whether the app's own copy is gone
    /// afterwards: with none set (the usual case; only an unfinished move
    /// leaves one) nothing is removed and it is true, whatever other
    /// domains hold. It is false only if the removal did not take; the next
    /// launch then moves that copy again.
    static func retireLegacyKey(defaults: UserDefaults, domain: String) -> Bool {
        let key = RetiredDefaultsKey.lidGuardNtfyTopic
        guard defaults.persistentDomain(forName: domain)?[key] != nil else { return true }
        defaults.removeObject(forKey: key)
        return defaults.persistentDomain(forName: domain)?[key] == nil
    }
}
