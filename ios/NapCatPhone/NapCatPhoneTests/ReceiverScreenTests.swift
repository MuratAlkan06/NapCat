import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The screen's fixed copy, cadence and state mappings.
@Suite struct ReceiverScreenTests {
    /// The good outcome's sentence is unchanged; `ListStateTests` pins the
    /// others and when each shows.
    @Test func theEmptyStateSaysExactlyThis() {
        #expect(EmptyHero.noAlerts.message == "No alerts. Your Mac hasn't needed you.")
    }

    // MARK: The cap

    /// The cap is said once the list is full, and only then, in words
    /// built from the limit and in the caption register. A nominal line:
    /// VoiceOver reads it as written.
    @Test func theCapIsSaidOnceTheListIsFull() throws {
        for count in [0, 1, AlertFeed.listLimit - 1] {
            #expect(ReceiverScreen.capLine(rowCount: count) == nil, "\(count) rows")
        }
        let line = try #require(ReceiverScreen.capLine(rowCount: AlertFeed.listLimit))
        #expect(AlertFeed.listLimit == 50)
        #expect(line == PhoneLine(text: "Capped — the list keeps the latest 50 alerts", severity: .nominal))
        #expect(line.spoken == line.text)
        #expect(ReceiverScreen.capLine(rowCount: AlertFeed.listLimit + 1) == line)
        #expect(ListStateTests.captionRegisterFailures(line.text).isEmpty,
                "\(ListStateTests.captionRegisterFailures(line.text))")
        #expect(!ListStateTests.captionRegisterFailures("Last 50 alerts — older ones aren't shown.").isEmpty)
    }

    /// Words that would claim alerts exist beyond the list.
    static func claimsMoreAlerts(_ text: String) -> Bool {
        ["older", "aren't shown", "hidden", "more"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    /// At exactly the limit there may be nothing older (the query asks for
    /// at most that many), so the cap never claims older alerts exist.
    @Test func theCapNeverClaimsOlderAlertsExist() throws {
        let line = try #require(ReceiverScreen.capLine(rowCount: AlertFeed.listLimit))
        #expect(!Self.claimsMoreAlerts(line.text))
        // Not vacuous: the old line made the claim.
        #expect(Self.claimsMoreAlerts("Last 50 alerts — older ones aren't shown."))
    }

    /// A feed that fills up ends on the cap: 60 records fetched, 50 listed.
    @Test @MainActor func aFullFeedEndsOnTheCapLine() async {
        let many = (0..<60).map { AlertFeedTests.alert("session-\($0)", minutesAgo: Double($0)) }
        let feed = AlertFeed(source: ScriptedSource(account: .available, alerts: many),
                             notifications: FixedNotificationGate(connection: .connected), isLive: true)
        await feed.refresh()
        #expect(feed.alerts.count == AlertFeed.listLimit)
        #expect(ReceiverScreen.capLine(rowCount: feed.alerts.count) != nil)
    }

    // MARK: Where the cat sits, and when he may groom (#409)

    @MainActor static func screen(_ connection: ConnectionState, _ fetch: FetchStatus = .fetched, listed: Bool = true,
                                  waiting: Bool = false, ended: Bool = false, replies: Int = 0, pairing: PhoneLine? = nil) -> ReceiverScreen {
        ReceiverScreen(alerts: listed ? [ListStateTests.row] : [], connection: connection, fetch: fetch,
                       requests: waiting ? [Self.waiting("Bash", project: "napcat", minutesAgo: 2)] : [],
                       answerLines: ended ? [AnswerLineTests.ended(Self.waiting("Write", project: "napcat", minutesAgo: 12))] : [], replies: replies,
                       pairingLine: pairing)
    }

    /// On the first block there is, in the order they stand in; on none
    /// while the list is empty, whose own cat sits on the floor.
    /// AMENDED (#453, deliberate): the pairing's line is one block more, under
    /// the replies and over the no-push card (was: the replies, then that card).
    @Test @MainActor func theCatSitsOnTheFirstBlock() {
        let lines: [PhoneLine?] = [nil, PairingLineTests.note, PairingLineTests.warning]
        for connection in ConnectionState.allCases {
            let last: ReceiverScreen.Block = connection == .pushNotSetUp ? .noPush : .days
            for (waiting, ended) in [(false, false), (true, false), (false, true), (true, true)] {
                for (replies, line) in [0, 2].flatMap({ count in lines.map { (count, $0) } }) {
                    let under: ReceiverScreen.Block = line == nil ? last : .pairingLine
                    let below: ReceiverScreen.Block = ended ? .ended : replies > 0 ? .replies : under
                    let want: ReceiverScreen.Block = connection == .notificationsOff ? .permission : waiting ? .waiting : below
                    let what = "\(connection) \(waiting) \(ended) \(replies) \(line?.text ?? "paired")"
                    let (screen, empty) = (Self.screen(connection, waiting: waiting, ended: ended, replies: replies, pairing: line),
                                           Self.screen(connection, listed: false, waiting: waiting, ended: ended, replies: replies, pairing: line))
                    #expect(screen.seat == want, "\(what)")
                    #expect(empty.seat == nil, "\(what)")
                }
            }
        }
    }

    /// He grooms only while all is well: connected, no failed query, no
    /// prompt waiting, and no line of one that has ended (#437). While checking
    /// and in every state of trouble he sits.
    /// AMENDED (#453, deliberate): beside a warning about the pairing he sits
    /// too, and a note about it leaves him as he is (was: neither was there).
    @Test @MainActor func theCatGroomsOnlyWhileAllIsWell() {
        for listed in [false, true] {
            #expect(Self.screen(.connected, listed: listed).allIsWell)
            #expect(Self.screen(.connected, listed: listed, replies: 2).allIsWell)
            #expect(!Self.screen(.connected, listed: listed, waiting: true).allIsWell, "a prompt waits")
            #expect(!Self.screen(.connected, listed: listed, ended: true).allIsWell, "a prompt's answer did not go out")
            for (key, line) in PairingLineTests.table(.faceID) {
                #expect(Self.screen(.connected, listed: listed, pairing: line).allIsWell == (line?.severity != .warning), "\(key)")
                #expect(!Self.screen(.connected, listed: listed, waiting: true, pairing: line).allIsWell, "\(key), and a prompt waits")
            }
            #expect(!Self.screen(.connected, .failed, listed: listed).allIsWell, "the query failed")
            for connection in ConnectionState.allCases where connection != .connected {
                for fetch in FetchStatus.allCases { #expect(!Self.screen(connection, fetch, listed: listed).allIsWell, "\(connection) \(fetch)") }
            }
        }
        #expect(!Self.screen(.connected, .pending, listed: false).allIsWell, "the query has not answered")
    }

    /// Once, wherever he sat: every cat on the screen is told whether to
    /// groom by the one flag, and each raises it when he has.
    static let once: [String] = [
        "@State private var hasGroomed = false",
        "private var grooms: Bool { allIsWell && !hasGroomed }",
        "Shelf(name: name, holdsCat: holdsCat, grooms: grooms, groomed: { hasGroomed = true })",
        "shelf(name, holdsCat: block == seat)",
        ListStateTests.heroSite,
    ]

    @Test func theCatGroomsOnce() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let screen = SettingsReachabilityTests.flat(try #require(app.first { $0.path == ListStateTests.screenFile }).text)
        for shape in Self.once { #expect(screen.contains(shape), "the screen lost '\(shape)'") }
        #expect(CloudKitStructureTests.occurrences(of: "hasGroomed = false", in: screen) == 1, "nothing lowers it again")
        #expect(CloudKitStructureTests.occurrences(of: "CatView(", in: screen) == 0, "he comes with a shelf or the hero")
        // One shelf over each block, an unnamed one over either card, each
        // block under its own condition alone, in this order; the days last,
        // the cat on the first of them alone.
        // AMENDED (#437, deliberate): one shelf more, over the ended prompts'
        // lines, between the waiting ones' and the replies' (was: five).
        // AMENDED (#453, deliberate): one shelf more, over the pairing's line,
        // between the replies' and the no-push card's (was: six).
        let shelves: [String] = ["if connection.showsPermissionRow { section(.permission) { PermissionRow()",
                                 "if !requests.isEmpty { section(.waiting, Self.waitingHeader)", "if !ended.isEmpty { section(.ended) {",
                                 "if replies > 0 { section(.replies, Self.repliesHeader)",
                                 "if let pairingLine { section(.pairingLine) { CaptionLine(line: pairingLine)",
                                 "if connection.showsNoPushRow { section(.noPush) { NoPushRow()",
                                 "case .rows, .staleRows: AlertDays(alerts: alerts) { day, isFirst in shelf(day, holdsCat: isFirst && seat == .days) }"]
        for shelf in shelves { #expect(CloudKitStructureTests.occurrences(of: shelf, in: screen) == 1, "\(shelf)") }
        let places: [String.Index] = shelves.compactMap { screen.range(of: $0)?.lowerBound }
        #expect(places == places.sorted(), "the blocks' order")
    }

    /// The no-push card as the screen shows it: there exactly while push is
    /// not confirmed, with alerts listed and without, and in no other state.
    /// The page is longer by the card, and by nothing else.
    @Test @MainActor func theNoPushCardStandsInItsStateOnly() async throws {
        // Every state fits beside the name here, so the header is one height.
        let size = CGSize(width: 440, height: 1600)
        for listed in [true, false] {
            var lengths: [ConnectionState: CGFloat] = [:]
            for connection in [ConnectionState.checking, .connected, .pushNotSetUp] {
                lengths[connection] = try await Self.page(Self.screen(connection, listed: listed), at: .large, in: size).content
            }
            let plain: CGFloat = try #require(lengths[.connected])
            #expect(abs(try #require(lengths[.checking]) - plain) <= 1, "listed \(listed): \(lengths)")
            #expect(try #require(lengths[.pushNotSetUp]) - plain > ThemeID.fallback.theme.minTouchTarget, "listed \(listed): \(lengths)")
        }
    }

    /// It never pushes a prompt or the replies down: what waits looks the
    /// same, in the same place, with the card there and without it.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) @MainActor
    func theNoPushCardLeavesWhatWaitsInItsPlace(_ text: DynamicTypeSize) async throws {
        func shown(_ connection: ConnectionState) async throws -> (picture: Picture, top: Int, ends: [Int]) {
            let screen = Self.screen(connection, waiting: true, replies: 2)
            let live = try LiveView(screen, size: CGSize(width: 440, height: 2000), text: text)
            defer { live.close() }
            let picture = try await live.picture()
            let top = Int((try #require(live.listTop) * live.scale).rounded())
            let ink: UInt32 = PaletteLint.SRGB(ThemeID.fallback.theme.ink, .light).hex
            let across = Int((440 - 2 * ThemeID.fallback.theme.margin - 4) * live.scale)
            let edges: [Int] = picture.rows(holding: ink, atLeast: across, in: top..<picture.height)
            // The last row of each edge: a card's upper one, then its lower.
            return (picture, top, edges.filter { !edges.contains($0 + 1) }.map { $0 - top })
        }
        let (without, with) = (try await shown(.connected), try await shown(.pushNotSetUp))
        #expect(without.ends.count >= 6 && with.ends.count >= 6, "vacuity: \(without.ends) \(with.ends)")
        // The waiting card and the replies card: four edges.
        #expect(zip(without.ends, with.ends).prefix(4).allSatisfy { abs($0 - $1) <= 1 }, "\(without.ends) \(with.ends)")
        #expect(abs(without.ends[5] - with.ends[5]) > 20, "vacuity: the next card is another one")
        if with.top == without.top {
            #expect(with.picture.looksLike(without.picture, in: with.top..<(with.top + with.ends[3])))
        }
    }

    /// Straight under the prompts it reads as another thing: it stands
    /// further from the last one than two prompts stand apart (#411).
    @Test @MainActor func theNoPushCardStandsApartFromThePrompts() async throws {
        let prompts = [Self.waiting("Bash", project: "napcat", minutesAgo: 2), Self.waiting("Write", project: "napcat", minutesAgo: 3)]
        let screen = ReceiverScreen(alerts: [ListStateTests.row], connection: .pushNotSetUp, fetch: .fetched, requests: prompts)
        let live = try LiveView(screen, size: CGSize(width: 440, height: 1200))
        defer { live.close() }
        let picture = try await live.picture()
        let ink: UInt32 = PaletteLint.SRGB(ThemeID.fallback.theme.ink, .light).hex
        let top = Int(try #require(live.listTop) * live.scale)
        let across = Int((440 - 2 * ThemeID.fallback.theme.margin - 4) * live.scale)
        let rows: [Int] = picture.rows(holding: ink, atLeast: across, in: top..<picture.height)
        // Each edge's first row and last: a card's upper one, then its lower
        // one with the shadow.
        let starts: [Int] = rows.filter { !rows.contains($0 - 1) }, ends: [Int] = rows.filter { !rows.contains($0 + 1) }
        try #require(starts.count >= 6 && starts.count == ends.count, "\(starts) \(ends)")
        let (between, over): (Int, Int) = (starts[2] - ends[1], starts[4] - ends[3])
        #expect(between > 0 && CGFloat(over - between) >= 8 * live.scale, "\(between) between two prompts, \(over) over the card")
    }

    // MARK: The cards about notifications and the empty state at every text size (#392)

    /// The scroll view `content` stands in, laid out in a window of `size`
    /// at the text size `text`: how tall its content is, and its visible
    /// part.
    @MainActor static func page(_ content: some View, at text: DynamicTypeSize, in size: CGSize) async throws -> (content: CGFloat, visible: CGFloat) {
        let live = try LiveView(content, size: size, text: text)
        defer { live.close() }
        try await live.run()
        let found = try #require(live.scrollView)
        return (found.contentSize.height, found.bounds.inset(by: found.adjustedContentInset).height)
    }

    /// The permission row's words, and the no-push row's (#409), are whole at
    /// every text size, on every width of screen: each of its texts, as laid
    /// out in its card, draws every character it holds.
    @Test(arguments: DynamicTypeSize.allCases) @MainActor func theCardsWordsAreWhole(_ text: DynamicTypeSize) {
        let margins: CGFloat = 2 * ThemeID.fallback.theme.margin
        for screen: CGFloat in [320, 375, 402, 440] {
            let cards: [(words: [String], texts: [[[Int]]])] = [
                ([PermissionRow.title, PermissionRow.detail, PermissionRow.action],
                 VisibleWhitespaceTests.readBack(PermissionRow().themedCard(castsShadow: false), width: screen - margins, size: text)),
                ([NoPushRow.line.text], VisibleWhitespaceTests.readBack(NoPushRow().themedCard(castsShadow: false), width: screen - margins, size: text)),
            ]
            for (words, texts) in cards {
                #expect(texts.count == words.count)
                for (word, lines) in zip(words, texts) {
                    let held: Set<Int> = Set(word.utf16.enumerated().filter { $0.element != 0x20 }.map(\.offset))
                    let missing: Set<Int> = held.subtracting(lines.flatMap { $0 })
                    #expect(missing.isEmpty, "\(screen): '\(word)' is cut, \(missing.count) characters not drawn")
                }
            }
        }
    }

    /// The no-push card (#409): shown only while the account works and push
    /// is not confirmed, a warning with its glyph. What it says of the app
    /// holds: it claims no silence it cannot know ("may"), and the pass of
    /// every opening and every pull asks for the subscription again.
    @Test @MainActor func theNoPushCardSaysWhatTheAppDoes() async throws {
        #expect(ConnectionState.allCases.filter(\.showsNoPushRow) == [.pushNotSetUp])
        #expect(NoPushRow.line == PhoneLine(text: "Your iPhone may not buzz. NapCat tries again whenever you open the app or pull down.",
                                            severity: .warning))
        #expect(NoPushRow.line.spoken.hasPrefix("Warning: Your iPhone may not buzz."))
        #expect(UIImage(systemName: try #require(NoPushRow.line.severity.symbol)) != nil)
        // The feed asks the source again on every pass, an opening's and a
        // pull's; the live source asks for the subscription while it is not
        // confirmed.
        let source = ScriptedSource(account: .availableWithoutPush, alerts: [])
        let feed = AlertFeed(source: source, notifications: FixedNotificationGate(connection: .connected), isLive: true)
        await feed.start()
        #expect(feed.connection == .pushNotSetUp)
        #expect(await source.connects == 1)
        await feed.refresh()
        await feed.pullToRefresh()
        #expect(await source.connects == 3)
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let live = SettingsReachabilityTests.flat(try #require(app.first { $0.path == CloudKitStructureTests.cloudKitFile }).text)
        #expect(live.contains("if !subscriptionReady { subscriptionReady = await ensureSubscription() }"))
        #expect(SettingsReachabilityTests.flat(try SettingsReachabilityTests.rootCode())
            .contains("guard phase == .active else { return } Task { await feed.refresh() }"))
    }

    /// The empty state's box is most of the screen's visible part, under the
    /// header, or as tall as its hero where that is taller, so the hero's
    /// text stays in its box and off what stands above it. The box is the
    /// page's height less what stands around it, and a very tall screen
    /// gives that.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) @MainActor func theEmptyStatesBoxGrowsWithItsText(_ text: DynamicTypeSize) async throws {
        let theme = ThemeID.fallback.theme
        let screen = ReceiverScreen(alerts: [], connection: .iCloudUnavailable, fetch: .failed)
        #expect(screen.list == .empty(.iCloudUnavailable))
        #expect(HeroBox.share == 0.8)
        let hero = UIHostingController(rootView: EmptyStateView(hero: .iCloudUnavailable).environment(\.dynamicTypeSize, text))
        var outgrown: [CGFloat] = []
        for size in [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 420, height: 912)] {
            let tall = try await Self.page(screen, at: text, in: CGSize(width: size.width, height: 3000))
            let around: CGFloat = tall.content - HeroBox.share * tall.visible
            let real = try await Self.page(screen, at: text, in: size)
            let box: CGFloat = real.content - around
            let share: CGFloat = HeroBox.share * real.visible
            let needed: CGFloat = hero.sizeThatFits(in: CGSize(width: size.width - 2 * theme.margin, height: 10_000)).height
            let expected: CGFloat = max(share, needed)
            #expect(abs(box - expected) <= 1, "\(size): \(box), not \(expected)")
            if needed > share { outgrown.append(size.height) }
        }
        let small: [CGFloat] = text == .large ? [] : [667]
        #expect(outgrown == small, "the text needs more than the share at the largest size on the small screen alone")
    }

    // MARK: Pull to refresh

    /// AMENDED (#194): the screen is handed the prompts waiting here and the
    /// way to open one, and the pull reads the prompts too, after the feed's
    /// pass, with the owner's switch.
    /// AMENDED (#368): the screen is handed how many replies the live board
    /// shows and the way to open them, and the pull reads the board too,
    /// last, with the owner's Replies switch.
    /// AMENDED (#422, deliberate): each way to open one is an event of the
    /// root's one function (was: a flag of its own set by each).
    /// AMENDED (#437, deliberate): the screen is handed what it says of each
    /// answer, read for now (was: the prompts and the way to open one).
    /// AMENDED (#453, deliberate): and what it says of the pairing, from the key
    /// state the inbox holds (was: nothing of it).
    static let pull = "ReceiverScreen(alerts: feed.alerts, connection: feed.connection, fetch: feed.fetch, "
        + "requests: inbox.pendingRequests, open: { hear(.chosen(.prompt($0.id))) }, answerLines: inbox.answerLines(at: .now), "
        + "replies: inbox.replies?.cards(at: .now).count ?? 0, openReplies: { hear(.chosen(.replies)) }, "
        + "pairingLine: PairingLine.line(for: inbox.keyHealth, inbox.biometry.kind), "
        + "openSettings: { hear(.chosen(.settings)) }) .refreshable { await feed.pullToRefresh() await inbox.syncPrompts(switchedOn: approvals) "
        + "await inbox.replies?.sync(switchedOn: repliesOn) }"

    /// The list pulls down to refresh, through the feed's waiting pull (a
    /// plain refresh can return before anything is checked, ending the
    /// system's spinner early). SwiftUI composition cannot be driven
    /// headlessly, so this locks the source, and runs against mutants.
    @Test func theListPullsToRefreshThroughTheFeed() throws {
        let root = try SettingsReachabilityTests.rootCode()
        #expect(SettingsReachabilityTests.flat(root).contains(Self.pull))
        let mutants = [
            root.replacingOccurrences(of: "                .refreshable {\n", with: "                .task {\n"),
            root.replacingOccurrences(of: "await feed.pullToRefresh()", with: "await feed.refresh()"),
            root.replacingOccurrences(of: "                    await inbox.syncPrompts(switchedOn: approvals)\n                    await inbox.replies",
                                      with: "                    await inbox.replies"),
            root.replacingOccurrences(of: "                    await inbox.replies?.sync(switchedOn: repliesOn)\n                }\n",
                                      with: "                }\n"),
            root.replacingOccurrences(of: "requests: inbox.pendingRequests,", with: "requests: inbox.requests,"),
        ]
        for mutant in mutants {
            #expect(mutant != root, "a mutation did not apply")
            #expect(!SettingsReachabilityTests.flat(mutant).contains(Self.pull))
        }
    }

    // MARK: Waiting rows (F4, #194)

    static let ageStart = Date(timeIntervalSince1970: 1_800_000_000)

    static func waiting(_ tool: String, project: String, minutesAgo: Double) -> PendingRequest {
        let created: Date = ageStart.addingTimeInterval(-minutesAgo * 60)
        return PendingRequest(id: RequestFixtures.id(UInt64(tool.count) + 1), toolName: tool, inputPreview: "{}", projectLabel: project,
                              createdAt: created, expiresAt: created.addingTimeInterval(PendingRequest.timeToLive))!
    }

    /// #194 design review: a waiting row says how long ago its prompt came,
    /// in the alert rows' words, and VoiceOver hears it after the tool and
    /// the project ("Bash permission prompt, project napcat, 2 minutes ago");
    /// a Mac clock running ahead reads as now, never in the future.
    @Test func aWaitingRowSaysHowLongAgoItsPromptCame() {
        let now: Date = Self.ageStart
        let bash: PendingRequest = Self.waiting("Bash", project: "napcat", minutesAgo: 2)
        let read: PendingRequest = Self.waiting("Read", project: "", minutesAgo: 2)
        let full: String = AlertRow.relative(bash.createdAt, to: now, style: .full)
        #expect(ReceiverScreen.age(of: bash, at: now, style: .short) == AlertRow.relative(bash.createdAt, to: now, style: .short))
        #expect(ReceiverScreen.age(of: bash, at: now, style: .full) == full)
        #expect(ReceiverScreen.spoken(bash, at: now) == "Bash permission prompt, project napcat, \(full)")
        #expect(ReceiverScreen.spoken(read, at: now) == "Read permission prompt, \(full)")
        if Locale.current.language.languageCode == .english {
            #expect(ReceiverScreen.spoken(bash, at: now) == "Bash permission prompt, project napcat, 2 minutes ago")
        }
        let ahead: PendingRequest = Self.waiting("Edit", project: "napcat", minutesAgo: -3)
        #expect(ReceiverScreen.age(of: ahead, at: now, style: .full) == AlertRow.relative(now, to: now, style: .full))
        #expect(!ReceiverScreen.spoken(bash, at: now).contains(bash.inputPreview), "nothing of the input")
    }

    /// The whole card is the tap target: at least the theme's touch target
    /// tall in every theme, with a project line or without one.
    @MainActor
    @Test(arguments: ThemeID.allCases)
    func aWaitingCardIsAtLeastATouchTargetTall(_ id: ThemeID) throws {
        let theme: Theme = id.theme
        for project in ["napcat", ""] {
            let card = WaitingCard(request: Self.waiting("Bash", project: project, minutesAgo: 2), now: Self.ageStart)
                .environment(\.theme, theme)
            let renderer = ImageRenderer(content: card)
            renderer.proposedSize = ProposedViewSize(width: 343, height: nil)
            renderer.scale = 1
            let image: UIImage = try #require(renderer.uiImage)
            #expect(image.size.height >= theme.minTouchTarget, "\(id), project '\(project)': \(image.size.height)")
        }
    }

    /// The waiting row's composition (#194 design review), as its source
    /// says it: the card is its button's whole label (so all of it is the
    /// tap target and all of it dims as pressed), its own touch target tall;
    /// the age sits on the tool name's line; the chevron is centred on the
    /// card; VoiceOver hears the row with its age, under the minute's redraw
    /// the alerts use. AMENDED (#411): the card is the accent's, and its words
    /// are measured as drawn (`AlertRowTests`).
    /// AMENDED (#437, deliberate): the row's label takes the line under its
    /// card, which it says first (was: the request and the time alone).
    static let waitingShapes: [String] = [
        "TimelineView(.periodic(from: .now, by: 60)) { context in Button { open(request) } label: { "
            + "WaitingCard(request: request, now: context.date) } .buttonStyle(.plain) .accessibilityElement(children: .ignore) "
            + ".accessibilityLabel(Self.spoken(request, line: line, at: context.date)) .accessibilityHint(Self.openHint) "
            + ".accessibilityAddTraits(.isButton) }",
        "var body: some View { HStack(alignment: .center, spacing: theme.innerGap) { Group { if typeSize.isAccessibilitySize { "
            + "VStack(alignment: .leading, spacing: theme.innerGap) { tile whole(tool, theme.toolFont) project whole(age, theme.bodyFont) } } else {",
        "HStack(alignment: .firstTextBaseline, spacing: 0) { Text(verbatim: tool).font(theme.toolFont) Spacer(minLength: theme.innerGap) "
            + "Text(verbatim: age).font(theme.bodyFont) }",
        "private var age: String { ReceiverScreen.age(of: request, at: now, style: .short) }",
        ".frame(maxWidth: .infinity, alignment: .leading) Image(systemName: ReceiverScreen.openSymbol) .font(theme.cardFont) } "
            + ".foregroundStyle(theme.onAccent) .themedCard(fill: theme.accent) .frame(minHeight: theme.minTouchTarget) .contentShape(Rectangle()) }",
    ]

    static func waitingFailures(_ screen: String) -> [String] {
        let code: String = SettingsReachabilityTests.flat(screen)
        var failures: [String] = waitingShapes.filter { !code.contains($0) }.map { "the waiting row lost '\($0)'" }
        // AMENDED (#368): and the replies card, inside its button too.
        // AMENDED (#409): and the no-push row's.
        // AMENDED (#411): an alert has none, and the two rows that are only
        // read lie flat.
        // AMENDED (#437, deliberate): five cards, three of them flat: an ended
        // prompt's line has one, only read (was: four, two of them flat).
        // AMENDED (#453, deliberate): six cards, four of them flat: the
        // pairing's line has one, only read (was: five, three of them flat).
        for (card, count) in [(".themedCard(", 6), (".themedCard(castsShadow: false)", 4), (".themedCard(fill: theme.accent)", 1), (".themedCard()", 1)]
            where CloudKitStructureTests.occurrences(of: card, in: code) != count {
            failures.append("six cards: the permission row, an ended prompt, the pairing's line and the no-push row, flat, a waiting prompt and the replies "
                            + "(each inside its button)")
        }
        return failures
    }

    @Test func theWholeWaitingCardOpensItsPrompt() throws {
        let app: [CloudKitStructureTests.Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let screen: String = try #require(app.first { $0.path == ListStateTests.screenFile }).text
        #expect(Self.waitingFailures(screen).isEmpty, "\(Self.waitingFailures(screen))")
        #expect(UIImage(systemName: ReceiverScreen.openSymbol) != nil)
        let mutants: [(String, String)] = [
            ("the card outside the label", screen
                .replacingOccurrences(of: "                                        .buttonStyle(.plain)\n",
                                      with: "                                        .buttonStyle(.plain)\n                                        .themedCard(fill: theme.accent)\n")
                .replacingOccurrences(of: "        .themedCard(fill: theme.accent)\n        .frame(minHeight: theme.minTouchTarget)\n",
                                      with: "        .frame(minHeight: theme.minTouchTarget)\n")),
            ("a second card around the button", screen.replacingOccurrences(
                of: "                                        .accessibilityAddTraits(.isButton)\n",
                with: "                                        .accessibilityAddTraits(.isButton)\n                                        .themedCard()\n")),
            ("no touch-target floor", screen.replacingOccurrences(of: "        .frame(minHeight: theme.minTouchTarget)\n", with: "")),
            ("the chevron on the first line", screen.replacingOccurrences(
                of: "HStack(alignment: .center, spacing: theme.innerGap) {\n            Group {",
                with: "HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {\n            Group {")),
            ("no age", screen.replacingOccurrences(of: "                                    Text(verbatim: age).font(theme.bodyFont)\n", with: "")),
            ("VoiceOver without the age", screen.replacingOccurrences(
                of: ".accessibilityLabel(Self.spoken(request, line: line, at: context.date))", with: ".accessibilityLabel(request.toolName)")),
            ("VoiceOver without the line", screen.replacingOccurrences(of: "Self.spoken(request, line: line, at:", with: "Self.spoken(request, at:")),
            ("the age frozen at launch", screen.replacingOccurrences(
                of: "TimelineView(.periodic(from: .now, by: 60)) { context in", with: "Group {")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != screen, "canary '\(name)' did not apply")
            #expect(!Self.waitingFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    /// #368: the replies card is one VoiceOver element, as a waiting row
    /// is: its words as its label, with its hint, read as a button; the
    /// chevron is not read on its own. The card's button, whole, closes the
    /// replies' block.
    static let repliesShape: String = "Button { openReplies() } label: { HStack(alignment: .center, spacing: theme.innerGap * 2) { "
        + "Text(Self.repliesLine(replies)) .font(theme.cardFont) .foregroundStyle(theme.ink) Spacer(minLength: theme.innerGap) "
        + "Image(systemName: Self.openSymbol) .font(theme.cardFont) .foregroundStyle(theme.accent) } .themedCard() "
        + ".frame(minHeight: theme.minTouchTarget) .contentShape(Rectangle()) } .buttonStyle(.plain) "
        + ".accessibilityElement(children: .ignore) .accessibilityLabel(Self.repliesLine(replies)) "
        + ".accessibilityHint(Self.repliesHint) .accessibilityAddTraits(.isButton) }"

    static func repliesCardFailures(_ screen: String) -> [String] {
        SettingsReachabilityTests.flat(screen).contains(repliesShape) ? [] : ["the replies card lost '\(repliesShape)'"]
    }

    @Test func theRepliesCardIsOneElement() throws {
        let app: [CloudKitStructureTests.Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let screen: String = try #require(app.first { $0.path == ListStateTests.screenFile }).text
        #expect(Self.repliesCardFailures(screen).isEmpty, "\(Self.repliesCardFailures(screen))")
        let element: String = "                            .buttonStyle(.plain)\n                            .accessibilityElement(children: .ignore)\n"
        let mutants: [(String, String)] = [
            ("the card read in parts", screen.replacingOccurrences(of: element, with: "                            .buttonStyle(.plain)\n")),
            ("the card without its words", screen.replacingOccurrences(of: "                            .accessibilityLabel(Self.repliesLine(replies))\n",
                                                                         with: "")),
            ("the card not read as a button", screen.replacingOccurrences(
                of: "                            .accessibilityHint(Self.repliesHint)\n                            .accessibilityAddTraits(.isButton)\n",
                with: "                            .accessibilityHint(Self.repliesHint)\n")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != screen, "canary '\(name)' did not apply")
            #expect(!Self.repliesCardFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }

    // MARK: Check again (the pull's single-step twin, WCAG 2.5.1)

    /// Offered exactly where the screen says it couldn't get alerts: the
    /// couldn't-check and iCloud heroes, and every stale note.
    @Test func checkAgainIsOfferedWhereTheScreenCouldNotGetAlerts() {
        #expect(CheckAgainAction.name == "Check again")
        let states = EmptyHero.allCases.map(ListState.empty) + [.rows] + StaleReason.allCases.map(ListState.staleRows)
        #expect(states.filter(\.offersCheckAgain) == [
            .empty(.iCloudUnavailable), .empty(.couldNotCheck), .staleRows(.couldNotCheck), .staleRows(.iCloudUnavailable),
        ])
    }

    static let checkAgainFile = "\(CloudKitStructureTests.appDir)/Screen/CheckAgainAction.swift"
    static let checkAgainAction =
        "content.accessibilityActions { if offered, let refresh { Button(Self.name) { Task { await refresh() } } } }"
    /// The screen reads the pull's action itself (inside the scroll view it
    /// is nil: seen on the simulator) and hands it to the hero and the note.
    static let checkAgainSites = [
        "@Environment(\\.refresh) private var refresh",
        "EmptyStateView(hero: hero, grooms: grooms, groomed: { hasGroomed = true }) "
            + ".checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)",
        // AMENDED (#409): and on the no-push card, which tells to pull.
        "NoPushRow().themedCard(castsShadow: false) .checkAgainAction(offered: true, refresh: refresh)",
        "CaptionLine(line: note) .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)",
    ]

    static func checkAgainFailures(root: String, screen: String, action: String) -> [String] {
        var failures: [String] = []
        if !SettingsReachabilityTests.flat(root).contains(pull) { failures.append("the pull is not the feed's pullToRefresh()") }
        if !SettingsReachabilityTests.flat(action).contains(checkAgainAction) { failures.append("missing: \(checkAgainAction)") }
        let screenCode = SettingsReachabilityTests.flat(screen)
        failures += checkAgainSites.filter { !screenCode.contains($0) }.map { "missing: \($0)" }
        return failures
    }

    /// The action runs the screen's refresh action: the very one the root's
    /// pull sets to `feed.pullToRefresh()`, so it is the same full pass. It
    /// sits on the hero and on the note. SwiftUI's accessibility tree cannot
    /// be driven headlessly, so this locks the source, and runs against
    /// mutants.
    @Test func checkAgainRunsThePullsFullPass() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let root = try SettingsReachabilityTests.rootCode()
        let screen = try #require(app.first { $0.path == ListStateTests.screenFile }).text
        let action = try #require(app.first { $0.path == Self.checkAgainFile }).text
        #expect(Self.checkAgainFailures(root: root, screen: screen, action: action).isEmpty,
                "\(Self.checkAgainFailures(root: root, screen: screen, action: action))")
        let mutants = [
            (root.replacingOccurrences(of: "await feed.pullToRefresh()", with: "await feed.refresh()"), screen, action),
            (root, screen.replacingOccurrences(
                of: "hasGroomed = true })\n                            .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)",
                with: "hasGroomed = true })"), action),
            (root, screen.replacingOccurrences(
                of: "CaptionLine(line: note)\n                        .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)",
                with: "CaptionLine(line: note)"), action),
            (root, screen.replacingOccurrences(
                of: "NoPushRow().themedCard(castsShadow: false)\n                                .checkAgainAction(offered: true, refresh: refresh)",
                with: "NoPushRow().themedCard(castsShadow: false)"), action),
            (root, screen.replacingOccurrences(of: "refresh: refresh)", with: "refresh: nil)"), action),
            (root, screen.replacingOccurrences(
                of: "@Environment(\\.refresh) private var refresh", with: "private let refresh: RefreshAction? = nil"), action),
            (root, screen, action.replacingOccurrences(of: "await refresh()", with: "_ = refresh")),
        ]
        for (mutantRoot, mutantScreen, mutantAction) in mutants {
            #expect(mutantRoot != root || mutantScreen != screen || mutantAction != action, "a mutation did not apply")
            #expect(!Self.checkAgainFailures(root: mutantRoot, screen: mutantScreen, action: mutantAction).isEmpty)
        }
    }

    // MARK: Connection pill

    @Test func theConnectionStatesReadAsTheirSeverity() {
        #expect(ConnectionState.checking.line == PhoneLine(text: "Checking…", severity: .nominal))
        #expect(ConnectionState.connected.line == PhoneLine(text: "Connected", severity: .nominal))
        #expect(ConnectionState.iCloudUnavailable.line == PhoneLine(text: "iCloud unavailable", severity: .error))
        #expect(ConnectionState.notificationsOff.line == PhoneLine(text: "Notifications off", severity: .warning))
        #expect(ConnectionState.pushNotSetUp.line == PhoneLine(text: "Connected — no push", severity: .warning))
        #expect(ConnectionState.checking.line.spoken == "Checking…")
        #expect(ConnectionState.notificationsOff.line.spoken == "Warning: Notifications off")
        #expect(ConnectionState.iCloudUnavailable.line.spoken == "Error: iCloud unavailable")
        #expect(ConnectionState.pushNotSetUp.line.spoken == "Warning: Connected — no push")
    }

    /// Never color alone: a non-nominal pill shows its severity's glyph. A
    /// nominal pill shows the iCloud check only once something is confirmed.
    @Test(arguments: ConnectionState.allCases)
    func thePillGlyphIsTheSeverityGlyphAndResolves(_ state: ConnectionState) {
        if let severityGlyph = state.line.severity.symbol {
            #expect(state.symbol == severityGlyph)
        } else {
            #expect(state.symbol == (state == .checking ? "icloud" : "checkmark.icloud"))
        }
        #expect(UIImage(systemName: state.symbol) != nil)
    }

    /// Only a confirmed state reads "Connected" on its own: never while
    /// checking, and never while nothing would be pushed.
    @Test func onlyTheConfirmedStateReadsPlainlyConnected() {
        #expect(ConnectionState.allCases.filter { $0.line.text == "Connected" } == [.connected])
        #expect(ConnectionState.allCases.filter { $0.symbol == "checkmark.icloud" } == [.connected])
    }

    @Test func onlyNotificationsOffShowsThePermissionRow() {
        #expect(ConnectionState.allCases.filter(\.showsPermissionRow) == [.notificationsOff])
        #expect(UIImage(systemName: PermissionRow.actionSymbol) != nil)
    }

    // MARK: Lanes

    /// The glyphs are the Mac panel's (`PanelSymbol.lidAlert`, `.sessionAlerts`).
    @Test func eachLanePresentsWithTheMacPanelsGlyph() {
        #expect(AlertWire.Lane.lid.title == "Lid alert")
        #expect(AlertWire.Lane.lid.symbol == "bell")
        #expect(AlertWire.Lane.lid.severity == .warning)
        #expect(AlertWire.Lane.session.title == "Session alert")
        #expect(AlertWire.Lane.session.symbol == "flag.checkered")
        #expect(AlertWire.Lane.session.severity == .nominal)
        for lane in AlertWire.Lane.allCases {
            #expect(UIImage(systemName: lane.symbol) != nil)
        }
    }

    // MARK: Launch options

    @Test func missingLaunchArgumentsGiveTheDefaults() {
        let options = LaunchOptions { _ in nil }
        #expect(options == LaunchOptions())
        #expect(options.fixture == .populated && options.connection == .connected)
    }

    @Test func launchArgumentsPickTheFixtureAndConnection() {
        let values = ["NapCatFixture": "empty", "NapCatConnection": "notificationsOff"]
        let options = LaunchOptions { values[$0] }
        #expect(options.fixture == .empty)
        #expect(options.connection == .notificationsOff)
    }

    @Test func unknownLaunchArgumentsFallBack() {
        let values = ["NapCatFixture": "lots", "NapCatConnection": "maybe"]
        #expect(LaunchOptions { values[$0] } == LaunchOptions())
    }

    /// Every probed state can be asked for; `checking` (no probe's answer)
    /// falls back like an unknown value.
    @Test func theConnectionArgumentTakesTheProbedStatesOnly() {
        for state in ConnectionState.probed {
            #expect(LaunchOptions { $0 == "NapCatConnection" ? state.rawValue : nil }.connection == state)
        }
        #expect(LaunchOptions { $0 == "NapCatConnection" ? "pushNotSetUp" : nil }.connection == .pushNotSetUp)
        #expect(LaunchOptions { $0 == "NapCatConnection" ? "checking" : nil } == LaunchOptions())
    }
}
