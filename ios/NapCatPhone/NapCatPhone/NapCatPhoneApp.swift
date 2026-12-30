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
/// One sheet at a time (#422): `sheet` is the one value that says what is up,
/// and each way in and each close goes through its one function
/// (`RootSheet.next`). A push the owner taps opens its prompt, or the replies,
/// only while nothing is up; otherwise the open sheet stays as it is, and
/// nothing opens later. As the app enters the background an open prompt's
/// sheet closes, with no animation; every other sheet stays (#435).
///
/// Settings opens from the gear in the main screen's header as a sheet: a
/// self-contained task beside the alert list (which has no hierarchy for a
/// push to extend), closed with Done or a swipe, the list kept as it was
/// underneath.
///
/// A forwarded permission prompt opens over it as a sheet too (F4, slice
/// S3), drawn in the same palette: a `-NapCatRequest` launch opens on its
/// fixture prompt; since #194, a row of the main screen's waiting list, or a
/// prompt push tapped while no sheet is up, opens that prompt.
///
/// Remote approvals (F4, #194): the owner's switch is kept in the app's
/// own defaults, set in Settings, and handed to the inbox at launch, on
/// every return to the foreground, on a pull, whenever it changes, and as
/// Settings or the launch's pairing sheet closes (a pairing made there can
/// make a stored on take effect, read at once); the inbox reads the prompts
/// then (`RequestInbox.syncPrompts`), never on a timer.
///
/// This iPhone's pairing (#453): the main screen is handed what there is to
/// say of it, from the key state the inbox holds, and that state is read again
/// each time the main screen comes into view: no sheet up and the app active.
/// So it is read as any sheet closes while the app is active and as the app
/// becomes active with none up, never in the background.
///
/// Replies (F4.1, #368): the owner's Replies switch is kept in the app's own
/// defaults, read here alone, set in Settings, and handed to the live reply
/// board at launch, on every return to the foreground, on a pull, whenever
/// it changes and as Settings closes (a pairing made or replaced there); the
/// board also reads as the inbox's pairing changes (a key committed or
/// removed in the app) and on an offer push, and drops what it verified as
/// the app enters the background. Its card on the main screen, or an offer
/// push tapped while no sheet is up, opens the replies as a sheet. Settings'
/// Stop Remote Control turns both switches off once a stop saved or may have
/// saved.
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
    /// The sheet that is up, or nothing (#422).
    @State private var sheet: RootSheet?
    @Environment(\.scenePhase) private var scenePhase

    init(feed: AlertFeed, inbox: RequestInbox, pairing: FixturePairing? = nil, opensSettings: Bool = false) {
        self.feed = feed
        self.inbox = inbox
        self.pairing = pairing
        let first = RootSheet.atLaunch(opensSettings: opensSettings, pairs: pairing != nil, prompt: inbox.requests.first?.id)
        _sheet = State(initialValue: RootSheet.next(nil, after: .launched(first)))
    }

    private func hear(_ event: RootSheet.Event) {
        sheet = RootSheet.next(sheet, after: event)
    }

    var body: some View {
        NavigationStack {
            ReceiverScreen(alerts: feed.alerts, connection: feed.connection, fetch: feed.fetch,
                           requests: inbox.pendingRequests, open: { hear(.chosen(.prompt($0.id))) },
                           answerLines: inbox.answerLines(at: .now),
                           replies: inbox.replies?.cards(at: .now).count ?? 0, openReplies: { hear(.chosen(.replies)) },
                           pairingLine: PairingLine.line(for: inbox.keyHealth, inbox.biometry.kind),
                           openSettings: { hear(.chosen(.settings)) })
                .refreshable {
                    await feed.pullToRefresh()
                    await inbox.syncPrompts(switchedOn: approvals)
                    await inbox.replies?.sync(switchedOn: repliesOn)
                }
                .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: Binding(get: { sheet }, set: { if $0 == nil { hear(.closed) } })) { shown in
            switch shown {
            case .settings:
                SettingsScreen(palette: $palette, notifications: feed.notificationPermission, pairing: inbox.pairing,
                               replies: $repliesOn, stop: inbox.stop,
                               approvals: $approvals)
            case .pairing:
                if let pairing {
                    PairingSheet(ceremony: pairing.ceremony, camera: pairing.camera)
                }
            case .prompt(let id):
                PendingRequestSheet(inbox: inbox, id: id)
            case .replies:
                if let board = inbox.replies {
                    ReplySheet(board: board, waiting: inbox.pendingRequests.count)
                }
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
            if phase == .background { withTransaction(\.disablesAnimations, true) { hear(.left) } }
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
        .onChange(of: sheet) { closed, _ in
            guard let closed else { return }
            if closed.readsPromptsAsItCloses { Task { await inbox.syncPrompts(switchedOn: approvals) } }
            if closed.readsRepliesAsItCloses { Task { await inbox.replies?.sync(switchedOn: repliesOn) } }
        }
        .onChange(of: sheet != nil, initial: true) { _, isUp in
            inbox.sheetIs(up: isUp)
            inbox.replies?.sheetIs(up: isUp)
        }
        .onChange(of: sheet == nil && scenePhase == .active) { _, isInView in
            if isInView { inbox.refreshKeyHealth() }
        }
        .onChange(of: inbox.keyHealth) { _, _ in
            Task { await inbox.replies?.refresh() }
        }
        .onChange(of: inbox.replies?.opening == true, initial: true) { _, opens in
            guard opens else { return }
            hear(.tapped(.replies))
            inbox.replies?.opened()
        }
        .onChange(of: inbox.opening, initial: true) { _, id in
            guard let id else { return }
            if inbox.entries[id] != nil { hear(.read(id)) }
            inbox.opened()
        }
    }
}

#Preview("Main screen") {
    ReceiverRoot(feed: AlertFeed.make(options: LaunchOptions(), now: .now, liveCapable: false),
                 inbox: RequestInbox.make(options: LaunchOptions(), now: .now))
}
