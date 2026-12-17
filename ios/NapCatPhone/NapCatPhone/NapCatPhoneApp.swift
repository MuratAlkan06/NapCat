import SwiftUI

/// NapCat Phone — the iOS receiver for the Mac's alerts (F3). A device build
/// shows the alerts the Mac writes to the owner's iCloud; simulator builds,
/// previews and tests show fixtures (`AlertSourceKind`, `LiveCapability`).
@main
struct NapCatPhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate
    private let opensSettings = LaunchOptions.fromLaunchArguments().screen == .settings
    /// The pairing screen's fixture, for a `-NapCatPairing` launch only.
    private let pairing = FixturePairing.make(options: LaunchOptions.fromLaunchArguments())
    /// The reply screen's fixture board, for a `-NapCatReply` launch only
    /// (F4.1, #362): such a launch shows the reply screen and nothing else.
    /// Nothing live builds a board.
    private let replies = FixtureReplies.make(options: LaunchOptions.fromLaunchArguments())

    var body: some Scene {
        WindowGroup {
            if let replies {
                ReplyRoot(board: replies)
            } else {
                ReceiverRoot(feed: appDelegate.feed, inbox: appDelegate.inbox, pairing: pairing, opensSettings: opensSettings)
            }
        }
    }
}

/// The screen over the live feed: the first refresh at launch, another on
/// every return to the foreground (the missed-alert reconciliation: whatever
/// arrived while the app was away is fetched on open), and one whenever the
/// owner pulls the list down. Everything below it, Settings included, is
/// drawn in the owner's palette.
///
/// Settings opens from the gear in the main screen's toolbar as a sheet: a
/// self-contained task beside the alert list (which has no hierarchy for a
/// push to extend), closed with Done or a swipe, the list kept as it was
/// underneath.
///
/// A forwarded permission prompt opens over it as a sheet too (F4, slice
/// S3), drawn in the same palette: a `-NapCatRequest` launch opens on its
/// fixture prompt; since #194, a row of the main screen's waiting list, or a
/// tapped prompt push, opens that prompt.
///
/// Remote approvals (F4, #194): the owner's switch is kept in the app's
/// own defaults, set in Settings, and handed to the inbox at launch, on
/// every return to the foreground, on a pull, whenever it changes, and as
/// Settings or the launch's pairing sheet closes (a pairing made there can
/// make a stored on take effect, read at once); the inbox reads the prompts
/// then (`RequestInbox.syncPrompts`), never on a timer.
///
/// Replies (F4.1, #368): the owner's Replies switch is kept in the app's own
/// defaults, read here alone, set in Settings, and handed to the live reply
/// board at launch, on every return to the foreground, on a pull, whenever
/// it changes and as Settings closes (a pairing made or replaced there); the
/// board also reads as the inbox's pairing changes (a key committed or
/// removed in the app) and on an offer push, and drops what it verified as
/// the app enters the background. Its card on the main screen, or a tapped
/// offer push, opens the replies as a sheet. Settings' Stop Remote Control
/// turns both switches off once a stop saved or may have saved.
///
/// The pairing screen (F4, slice S-PAIR-B) opens the same way for a
/// `-NapCatPairing` launch: its fixture ceremony scans the launch's code, if
/// it has one, as the sheet opens. The live pairing (slice S-PAIR-C1.6)
/// opens from Settings' Pair with Mac, on the owner's tap, and its code
/// comes from the camera alone.
struct ReceiverRoot: View {
    let feed: AlertFeed
    let inbox: RequestInbox
    let pairing: FixturePairing?

    /// The chosen palette, kept in the app's own defaults across launches.
    /// A missing or unknown stored value reads as the default.
    @AppStorage(PaletteID.storageKey) private var palette = PaletteID.fallback
    /// The owner's remote-approvals switch (`ApprovalsSwitch`), off unless set.
    @AppStorage(ApprovalsSwitch.storageKey) private var approvals = false
    /// The owner's Replies switch (`RepliesSwitch`), off unless set (#368).
    @AppStorage(RepliesSwitch.storageKey) private var repliesOn = false
    @State private var showsSettings: Bool
    /// Whether the replies sheet is up (#368).
    @State private var showsReplies = false
    /// The permission prompt shown as a sheet, if any.
    @State private var shownRequest: PendingRequest?
    @State private var showsPairing: Bool
    @Environment(\.scenePhase) private var scenePhase

    init(feed: AlertFeed, inbox: RequestInbox, pairing: FixturePairing? = nil, opensSettings: Bool = false) {
        self.feed = feed
        self.inbox = inbox
        self.pairing = pairing
        _showsSettings = State(initialValue: opensSettings)
        _showsPairing = State(initialValue: pairing != nil && !opensSettings)
        _shownRequest = State(initialValue: opensSettings ? nil : inbox.requests.first)
    }

    var body: some View {
        NavigationStack {
            ReceiverScreen(alerts: feed.alerts, connection: feed.connection, fetch: feed.fetch,
                           requests: inbox.pendingRequests, open: { shownRequest = $0 },
                           replies: inbox.replies?.cards(at: .now).count ?? 0, openReplies: { showsReplies = true })
                .refreshable {
                    await feed.pullToRefresh()
                    await inbox.syncPrompts(switchedOn: approvals)
                    await inbox.replies?.sync(switchedOn: repliesOn)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        SettingsGearButton { showsSettings = true }
                    }
                }
        }
        .sheet(isPresented: $showsSettings, onDismiss: { Task { await inbox.syncPrompts(switchedOn: approvals) } }) {
            SettingsScreen(palette: $palette, notifications: feed.notificationPermission, pairing: inbox.pairing,
                           replies: $repliesOn, stop: inbox.stop,
                           approvals: $approvals)
        }
        .sheet(item: $shownRequest) { request in
            PendingRequestSheet(inbox: inbox, id: request.id)
        }
        .sheet(isPresented: $showsPairing, onDismiss: { Task { await inbox.syncPrompts(switchedOn: approvals) } }) {
            if let pairing {
                PairingSheet(ceremony: pairing.ceremony, camera: pairing.camera)
            }
        }
        .sheet(isPresented: $showsReplies) {
            if let board = inbox.replies {
                ReplySheet(board: board)
            }
        }
        .environment(\.theme, ThemeID.fallback.theme(palette: palette))
        .task { await feed.start() }
        .task {
            if let pairing, let scan = pairing.scan { await pairing.ceremony.scanned(scan) }
        }
        .task { await inbox.syncPrompts(switchedOn: approvals) }
        .task { await inbox.replies?.sync(switchedOn: repliesOn) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { inbox.replies?.enteredBackground() }
            guard phase == .active else { return }
            Task { await feed.refresh() }
            Task { await inbox.syncPrompts(switchedOn: approvals) }
            Task { await inbox.replies?.sync(switchedOn: repliesOn) }
        }
        .onChange(of: approvals) { _, on in
            Task { await inbox.syncPrompts(switchedOn: on) }
        }
        .onChange(of: repliesOn) { _, on in
            Task { await inbox.replies?.sync(switchedOn: on) }
        }
        .onChange(of: showsSettings) { _, shown in
            guard !shown else { return }
            Task { await inbox.replies?.sync(switchedOn: repliesOn) }
        }
        .onChange(of: inbox.keyHealth) { _, _ in
            Task { await inbox.replies?.refresh() }
        }
        .onChange(of: inbox.replies?.opening == true, initial: true) { _, opens in
            guard opens else { return }
            showsReplies = true
            inbox.replies?.opened()
        }
        .onChange(of: inbox.opening, initial: true) { _, id in
            guard let id else { return }
            if let request = inbox.entries[id]?.request { shownRequest = request }
            inbox.opened()
        }
    }
}

#Preview("Main screen") {
    ReceiverRoot(feed: AlertFeed.make(options: LaunchOptions(), now: .now, liveCapable: false),
                 inbox: RequestInbox.make(options: LaunchOptions(), now: .now))
}
