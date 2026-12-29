import SwiftUI

/// Settings: one standard grouped Form in the current palette, each section
/// on the main screen's bordered block (`blockRow`).
///
/// - Notifications shows whether the iPhone may buzz, with the way to this
///   app's page in the system's notification settings.
/// - Pairing (F4 slice S-PAIR-C1.6, #172): Status says whether this iPhone
///   keeps a pairing key (`pairingStatus`), read as the screen draws, and
///   never that the Mac still accepts it. Pair with Mac opens the pairing
///   screen as a sheet over Settings, a new ceremony each time, and only on
///   the owner's tap. Shown only when the launch has a live pairing (a
///   request fixture launch, and previews, have none).
/// - Remote approvals (F4, #194), under Pairing and shown with it: the
///   phone's own switch (`ApprovalsSwitch`), off by default. It follows the
///   phone's pairing, read through the live pairing as the screen draws: on
///   a paired phone it shows and sets the stored choice it is handed and
///   nothing else (the root hands it to the inbox, and nothing tells the
///   Mac); on an unpaired one it shows off, a stored on included, cannot be
///   set, its label dims to the secondary ink as the switch does, and its
///   footer says to pair first.
/// - Replies (F4.1, #368), under Remote approvals and shown with it: the
///   phone's own Replies switch (`RepliesSwitch`), off by default, following
///   the phone's pairing exactly as the approvals switch does.
/// - Remote control (F4.1, #368): Stop Remote Control writes the stop
///   record (`RemoteStop`), after a confirmation and with no biometric
///   match, paired or not; shown whenever the launch can reach iCloud. After
///   a stop that saved or may have saved, it turns the phone's own two
///   switches off.
/// - Appearance picks the palette, each with a sample of its colors. A
///   palette changes colors only, and the whole app (this screen included)
///   redraws in it at once.
/// - About shows the running build, read from the bundle, and the project
///   site.
///
/// It works only on what it is handed and on the bundle's Info.plist: no
/// iCloud, no network of its own (the pairing it opens writes its one
/// record through the live pairing it is handed). Every color and font is a
/// theme token.
struct SettingsScreen: View {
    nonisolated static let title = "Settings"
    nonisolated static let done = "Done"
    nonisolated static let appearanceHeader = "Appearance"
    nonisolated static let paletteLabel = "Palette"
    nonisolated static let paletteFooter = "Changes colors only. Each palette follows your iPhone's light or dark appearance."
    nonisolated static let notificationsHeader = "Notifications"
    nonisolated static let statusLabel = "Status"
    nonisolated static let pairingHeader = "Pairing"
    nonisolated static let pairTitle = PairingScreen.title

    /// Where this iPhone's pairing stands, by the key it keeps and nothing
    /// else: no claim about the Mac, and no date. A change of the enrolled
    /// biometrics names the one this iPhone has.
    nonisolated static func pairingStatus(_ keyHealth: PhoneKeyring.Health, _ biometric: BiometryKind?) -> PhoneLine {
        let changed: String = biometric.map { "\($0.name) changed" } ?? "your biometrics changed"
        switch keyHealth {
        case .paired:
            return PhoneLine(text: "Paired", severity: .nominal)
        case .enrollmentChanged:
            return PhoneLine(text: "Changed — \(changed) since pairing", severity: .warning)
        case .unpaired(.neverPaired):
            return PhoneLine(text: "Not paired", severity: .info)
        case .unpaired(.enrollmentChanged):
            return PhoneLine(text: "Unpaired — \(changed), so this iPhone's key stopped working", severity: .warning)
        case .unpaired(.unreadable):
            return PhoneLine(text: "Unreadable — this iPhone couldn't read its key", severity: .warning)
        case .unpaired(.pairAgain):
            return PhoneLine(text: "Unpaired — this iPhone's pairing can't be used anymore", severity: .warning)
        }
    }

    /// What Paired means here, first in a paired phone's footer.
    nonisolated static let pairedFooterLead = "This iPhone keeps the key it made when you paired. "
        + "It can't tell whether your Mac still accepts it. "
    /// Names both of the Mac's buttons (a paired Mac shows Pair a New
    /// iPhone…), says the pane is NapCat's own, and names the biometric
    /// that comes with the scan: this phone's own (#175: a Touch ID phone
    /// read Face ID), or, on a phone with none, biometrics. On a phone that
    /// keeps a key it says first what that is worth.
    nonisolated static func pairingFooter(_ biometric: BiometryKind?, for keyHealth: PhoneKeyring.Health) -> String {
        let name: String = biometric?.name ?? "biometrics"
        return (ApprovalsSwitch.isCommitted(keyHealth) ? pairedFooterLead : "")
            + "On your Mac, choose Pair iPhone… or Pair a New iPhone… in NapCat's Settings › Claude, "
            + "then scan the code it shows and confirm with \(name)."
    }
    nonisolated static let approvalsHeader = "Remote approvals"
    nonisolated static let approvalsLabel = "Prompts on This iPhone"
    /// What the switch does today, on a paired phone: the prompts that reach
    /// it through iCloud are listed and announced here, with no claim about
    /// which Mac sent them (nothing on the phone checks that); a listed
    /// prompt can be answered here, each answer after Face ID or Touch ID,
    /// and its dialog on the Mac stays answerable in the terminal.
    nonisolated static let approvalsPairedFooter = "Shows permission prompts that reach this iPhone through your iCloud, "
        + "and notifies you when one is waiting. This iPhone can't check which Mac sent a prompt. "
        + "You can answer a listed prompt here with Face ID or Touch ID; its dialog stays answerable in the terminal on your Mac."
    /// On an unpaired phone, whose switch is off and cannot be set: pairing
    /// comes first, in the row above.
    nonisolated static let approvalsUnpairedFooter = "Pair this iPhone with your Mac above to see its permission prompts here."

    /// The footer for the phone's pairing as it stands.
    nonisolated static func approvalsFooter(for keyHealth: PhoneKeyring.Health) -> String {
        ApprovalsSwitch.isCommitted(keyHealth) ? approvalsPairedFooter : approvalsUnpairedFooter
    }

    nonisolated static let repliesHeader = "Replies"
    nonisolated static let repliesLabel = "Replies on This iPhone"
    /// What the Replies switch does, on a paired phone.
    nonisolated static let repliesPairedFooter = "Shows when a Claude session on your Mac is waiting for you, "
        + "and lets you send it one reply with Face ID or Touch ID."
    /// On an unpaired phone, whose Replies switch is off and cannot be set.
    nonisolated static let repliesUnpairedFooter = "Pair this iPhone with your Mac above to reply to its sessions here."

    /// The Replies footer for the phone's pairing as it stands.
    nonisolated static func repliesFooter(for keyHealth: PhoneKeyring.Health) -> String {
        ApprovalsSwitch.isCommitted(keyHealth) ? repliesPairedFooter : repliesUnpairedFooter
    }

    /// The Replies switch as its row shows and sets it, as the approvals
    /// switch's (`shownSwitch`): the stored choice on a phone with a
    /// committed key; off on any other, and nothing set there is kept.
    static func shownRepliesSwitch(_ stored: Binding<Bool>, keyHealth: PhoneKeyring.Health) -> Binding<Bool> {
        Binding(get: { RepliesSwitch.effective(stored: stored.wrappedValue, keyHealth: keyHealth) },
                set: { if ApprovalsSwitch.isCommitted(keyHealth) { stored.wrappedValue = $0 } })
    }

    nonisolated static let stopHeader = "Remote control"
    nonisolated static let stopTitle = "Stop Remote Control"
    nonisolated static let stopFooter = "Stops remote approvals and replies at your Mac, from this iPhone, with no Face ID. "
        + "They stay off until you turn them back on at your Mac."
    nonisolated static let stopConfirmTitle = "Stop remote control at your Mac?"
    nonisolated static let stopConfirmAction = "Stop"

    /// What the last stop came to, with its severity; nil before any. A
    /// stop that saved nothing is an error, one iCloud did not confirm a
    /// warning; each is drawn with its glyph and its words.
    nonisolated static func stopLine(_ phase: RemoteStop.Phase) -> PhoneLine? {
        switch phase {
        case .idle: nil
        case .stopping: PhoneLine(text: "Stopping…", severity: .nominal)
        case .stopped: PhoneLine(text: "Stopped. Turn remote control back on at your Mac.", severity: .nominal)
        case .failed: PhoneLine(text: "Not stopped — nothing was saved. Try again.", severity: .error)
        case .unconfirmed: PhoneLine(text: "iCloud did not confirm the stop. Try again to be sure.", severity: .warning)
        }
    }

    /// What VoiceOver hears as a stop comes to an outcome: the outcome's
    /// line, its severity first ("Error: Not stopped — …"); nothing as a
    /// stop starts.
    nonisolated static func stopAnnouncement(from old: RemoteStop.Phase, to new: RemoteStop.Phase) -> String? {
        guard old != new else { return nil }
        switch new {
        case .stopped, .failed, .unconfirmed: return stopLine(new)?.spoken
        case .idle, .stopping: return nil
        }
    }

    /// The haptic of what is announced as a stop comes to its outcome
    /// (`stopAnnouncement`): a success for a stop that was saved alone.
    nonisolated static func stopFeel(from old: RemoteStop.Phase?, to new: RemoteStop.Phase?) -> OutcomeFeel? {
        guard let old, let new, stopAnnouncement(from: old, to: new) != nil, let line = stopLine(new) else { return nil }
        return OutcomeFeel(line, isConfirmation: new == .stopped)
    }

    /// The switch as the row shows and sets it: the stored choice on a
    /// phone with a committed key; off on any other, whatever is stored,
    /// and nothing set there is kept (the row is disabled there too).
    static func shownSwitch(_ stored: Binding<Bool>, keyHealth: PhoneKeyring.Health) -> Binding<Bool> {
        Binding(get: { ApprovalsSwitch.effective(stored: stored.wrappedValue, keyHealth: keyHealth) },
                set: { if ApprovalsSwitch.isCommitted(keyHealth) { stored.wrappedValue = $0 } })
    }
    nonisolated static let aboutHeader = "About"
    nonisolated static let versionLabel = "Version"
    nonisolated static let siteLabel = "Website"
    nonisolated static let siteURL = URL(string: "https://muratalkan06.github.io/NapCat/")

    @Binding var palette: PaletteID
    let notifications: NotificationPermission
    /// The launch's live pairing, if it has one.
    var pairing: LivePairing?
    /// The owner's Replies switch, as the root keeps it (#368); off and fixed
    /// where none is handed in (previews).
    var replies: Binding<Bool> = .constant(false)
    /// Stop remote control, when the launch can reach iCloud (#368).
    var stop: RemoteStop?
    /// The owner's remote-approvals switch, as the root keeps it.
    @Binding var approvals: Bool
    var version = AppVersion(bundle: .main)

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The ceremony the pairing sheet runs: a new one for each tap. It is
    /// the sheet's item (#178): the sheet is up exactly while there is one,
    /// and its content is handed that ceremony, so it never opens blank.
    @State private var ceremony: PairingCeremony?
    /// Whether the stop's confirmation is up.
    @State private var confirmsStop = false

    var body: some View {
        NavigationStack {
            Form {
                notificationsSection
                if let pairing {
                    pairingSection(pairing)
                    approvalsSection(pairing.health())
                }
                // Replies, shown with Pairing too (#368).
                if let pairing {
                    repliesSection(pairing.health())
                }
                if let stop {
                    stopSection(stop)
                }
                appearance
                about
            }
            .holdsBlocks(in: theme)
            .environment(\.stacksGlyphs, typeSize.isAccessibilitySize)
            .scrollContentBackground(.hidden)
            .background(theme.ground.ignoresSafeArea())
            .font(theme.bodyFont)
            .navigationTitle(Self.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Self.done) { dismiss() }
                }
                ToolbarItem(placement: .principal) { SheetTitle(title: Self.title) }
            }
        }
        .tint(theme.accent)
        .sheet(item: $ceremony) { ceremony in
            if let pairing { PairingSheet(ceremony: ceremony, camera: pairing.camera) }
        }
        .onChange(of: stop?.phase) { old, new in
            guard let old, let new, let text = Self.stopAnnouncement(from: old, to: new) else { return }
            var spoken = AttributedString(text)
            spoken.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(spoken).post()
        }
        .outcomeFeel(of: stop?.phase) { Self.stopFeel(from: $0, to: $1) }
    }

    // MARK: Sections

    private var appearance: some View {
        Section {
            BlockEdge()
            // The picker's own rows, each told its place in the block: a
            // picker hands no background on to its options.
            Group(subviews: palettes) { rows in
                ForEach(rows) { row in
                    row.blockRow(isFirst: row.id == rows.first?.id, isLast: row.id == rows.last?.id, in: theme)
                }
            }
            BlockEdge()
        } header: {
            header(Self.appearanceHeader)
        } footer: {
            footer(Self.paletteFooter)
        }
    }

    private var palettes: some View {
        Picker(Self.paletteLabel, selection: $palette) {
            ForEach(PaletteID.allCases) { option in
                HStack(spacing: theme.innerGap * 2) {
                    PaletteSample(palette: option)
                    Text(option.displayName)
                        .foregroundStyle(theme.ink)
                }
                .tag(option)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    private var notificationsSection: some View {
        Section {
            BlockEdge()
            statusRow(notifications.line)
                .blockRow(isLast: false, in: theme)

            NotificationSettingsButton(title: notifications.action)
                .blockRow(isFirst: false, in: theme)
            BlockEdge()
        } header: {
            header(Self.notificationsHeader)
        } footer: {
            if let detail = notifications.detail {
                footer(detail)
            }
        }
    }

    /// Status: a line with its severity's glyph, and VoiceOver's one element.
    private func statusRow(_ line: PhoneLine) -> some View {
        LabeledContent {
            HStack(spacing: theme.innerGap) {
                if let glyph = line.severity.symbol {
                    Image(systemName: glyph)
                        .fontWeight(theme.symbolWeight)
                        .foregroundStyle(theme.tint(for: line.severity))
                }
                Text(line.text)
                    .foregroundStyle(theme.inkSecondary)
            }
        } label: {
            Text(Self.statusLabel)
                .foregroundStyle(theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.statusLabel)
        .accessibilityValue(line.spoken)
    }

    /// Two rows: where this iPhone's pairing stands, read as the screen draws,
    /// and Pair with Mac, which opens a new ceremony's sheet.
    private func pairingSection(_ pairing: LivePairing) -> some View {
        let keyHealth = pairing.health()
        return Section {
            BlockEdge()
            statusRow(Self.pairingStatus(keyHealth, pairing.biometric()))
                .blockRow(isLast: false, in: theme)
            Button(Self.pairTitle) {
                ceremony = pairing.makeCeremony()
            }
            .blockRow(isFirst: false, in: theme)
            BlockEdge()
        } header: {
            header(Self.pairingHeader)
        } footer: {
            footer(Self.pairingFooter(pairing.biometric(), for: keyHealth))
        }
    }

    /// One switch: the phone's own (#194), under Pairing, following the
    /// phone's pairing as it stands (`keyHealth`).
    private func approvalsSection(_ keyHealth: PhoneKeyring.Health) -> some View {
        Section {
            BlockEdge()
            Toggle(isOn: Self.shownSwitch($approvals, keyHealth: keyHealth)) {
                Text(Self.approvalsLabel)
                    .foregroundStyle(ApprovalsSwitch.isCommitted(keyHealth) ? theme.ink : theme.inkSecondary)
            }
            .disabled(!ApprovalsSwitch.isCommitted(keyHealth))
            BlockEdge()
        } header: {
            header(Self.approvalsHeader)
        } footer: {
            footer(Self.approvalsFooter(for: keyHealth))
        }
        .blockRow(in: theme)
    }

    /// One switch: the phone's own Replies switch (#368), under Remote
    /// approvals, following the phone's pairing as it stands (`keyHealth`).
    private func repliesSection(_ keyHealth: PhoneKeyring.Health) -> some View {
        Section {
            BlockEdge()
            Toggle(isOn: Self.shownRepliesSwitch(replies, keyHealth: keyHealth)) {
                Text(Self.repliesLabel)
                    .foregroundStyle(ApprovalsSwitch.isCommitted(keyHealth) ? theme.ink : theme.inkSecondary)
            }
            .disabled(!ApprovalsSwitch.isCommitted(keyHealth))
            BlockEdge()
        } header: {
            header(Self.repliesHeader)
        } footer: {
            footer(Self.repliesFooter(for: keyHealth))
        }
        .blockRow(in: theme)
    }

    /// One button: Stop Remote Control (#368), after a confirmation, with no
    /// biometric match, in the theme's error ink; off while a stop is out,
    /// its label dimmed to the secondary ink. Its footer says what the last
    /// stop came to, with its severity (`CaptionLine`), as the sheets draw an
    /// outcome, and VoiceOver hears each outcome as it comes.
    private func stopSection(_ stop: RemoteStop) -> some View {
        Section {
            BlockEdge()
            Button(role: .destructive, action: { confirmsStop = true }) {
                Text(Self.stopTitle)
                    .foregroundStyle(stop.phase == .stopping ? theme.inkSecondary : theme.error)
            }
            .disabled(stop.phase == .stopping)
            BlockEdge()
        } header: {
            header(Self.stopHeader)
        } footer: {
            if let line = Self.stopLine(stop.phase) {
                CaptionLine(line: line)
                    .outcomeLines()
                    .besideBlock(.bottom, in: theme)
            } else {
                footer(Self.stopFooter)
            }
        }
        .blockRow(in: theme)
        .confirmationDialog(Self.stopConfirmTitle, isPresented: $confirmsStop, titleVisibility: .visible) {
            Button(Self.stopConfirmAction, role: .destructive) {
                Task { await stopRemoteControl(stop) }
            }
        }
    }

    /// The stop, then, if it saved or may have saved, the phone's own two
    /// switches off.
    private func stopRemoteControl(_ stop: RemoteStop) async {
        guard await stop.stop() else { return }
        approvals = false
        replies.wrappedValue = false
    }

    private var about: some View {
        Section {
            BlockEdge()
            LabeledContent {
                Text(version.text)
                    .foregroundStyle(theme.inkSecondary)
            } label: {
                Text(Self.versionLabel)
                    .foregroundStyle(theme.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.versionLabel)
            .accessibilityValue(version.spoken)
            .blockRow(isLast: Self.siteURL == nil, in: theme)

            if let site = Self.siteURL {
                Link(destination: site) {
                    LinkOutLabel(title: Self.siteLabel)
                }
                .blockRow(isFirst: false, in: theme)
            }
            BlockEdge()
        } header: {
            header(Self.aboutHeader)
        }
    }

    // MARK: Type

    /// A section's name, as the main screen's.
    private func header(_ text: String) -> some View {
        Shelf(name: text, holdsCat: false)
            .textCase(nil)
            .besideBlock(.top, in: theme)
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(theme.detailFont)
            .foregroundStyle(theme.inkSecondary)
            .besideBlock(.bottom, in: theme)
    }
}

#Preview("Night Groom, notifications on") {
    @Previewable @State var palette = PaletteID.nightGroom
    SettingsScreen(palette: $palette, notifications: .on, approvals: .constant(false))
        .environment(\.theme, ThemeID.fallback.theme(palette: palette))
}

#Preview("Deep Cream, notifications off") {
    @Previewable @State var palette = PaletteID.deepCream
    SettingsScreen(palette: $palette, notifications: .off, approvals: .constant(false))
        .environment(\.theme, ThemeID.fallback.theme(palette: palette))
}
