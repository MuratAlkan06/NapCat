import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The main screen's header (#409): the name, the connection and the way to
/// Settings, laid out by what fits, whole at every text size, and in place
/// while the list scrolls under it.
@MainActor @Suite struct MainHeaderTests {
    static let theme = ThemeID.fallback.theme
    /// The iPhones' widths, the narrowest (a zoomed one) first.
    nonisolated static let widths: [CGFloat] = [320, 375, 390, 402, 420, 440]

    static func header(_ state: ConnectionState, scrolled: Bool = false) -> MainHeader {
        MainHeader(connection: state, scrolled: scrolled, openSettings: {})
    }

    static func width(_ content: some View, at size: DynamicTypeSize) -> CGFloat {
        UIHostingController(rootView: content.environment(\.dynamicTypeSize, size))
            .sizeThatFits(in: CGSize(width: 4000, height: 4000)).width
    }

    /// The name's and the state's text as the header lays them out: the
    /// name comes first, on every layout.
    static func drawn(_ state: ConnectionState, width: CGFloat, size: DynamicTypeSize) throws -> (name: TextProbe.Drawn, state: TextProbe.Drawn) {
        let texts = TextProbe.read(header(state), width: width, size: size).sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
        let name = try #require(texts.first { $0.lines.flatMap { $0 }.count == MainHeader.title.count && $0.frame.minX < theme.margin + 4 })
        let words = try #require(texts.first { $0.frame != name.frame })
        #expect(texts.count == 2, "\(state) \(width) \(size): \(texts.count) texts")
        return (name, words)
    }

    // MARK: Whole at every text size

    /// On every width, at every text size, in every state: the name is one
    /// line of its own six letters, the state one line of all its words, and
    /// neither runs past the margins, onto the other or under the gear.
    @Test(arguments: DynamicTypeSize.allCases)
    func theNameAndTheStateAreWhole(_ size: DynamicTypeSize) throws {
        for width in Self.widths {
            for state in ConnectionState.allCases {
                let place: Comment = "\(state) at \(width)"
                let (name, words) = try Self.drawn(state, width: width, size: size)
                #expect(name.lines == [Array(0..<MainHeader.title.utf16.count)], place)
                #expect(words.broken(in: state.line.text).isEmpty && words.lines.count == 1, place)
                #expect(name.frame.minX >= Self.theme.margin - 1, place)
                #expect(name.frame.maxX <= width - Self.theme.margin - Self.theme.minTouchTarget, place)
                #expect(words.frame.maxX <= width - Self.theme.margin + 1, place)
                #expect(!name.frame.intersects(words.frame.insetBy(dx: 0, dy: 4)), place)
                if words.frame.midY < name.frame.maxY {
                    #expect(words.frame.maxX <= width - Self.theme.margin - Self.theme.minTouchTarget + 1, place)
                }
            }
        }
    }

    /// Beside the name exactly where the row holds the name, the space
    /// between, the state and the gear; under it everywhere else. The text
    /// size alone never decides.
    @Test func theStateStandsBesideTheNameWhereItFits() throws {
        var beside: Set<String> = [], under: Set<String> = []
        for size in DynamicTypeSize.allCases {
            let name: CGFloat = Self.width(Text(MainHeader.title).font(Self.theme.titleFont), at: size)
            for state in ConnectionState.allCases {
                let pill: CGFloat = Self.width(ConnectionPill(state: state), at: size)
                let needed: CGFloat = name + 2 * Self.theme.innerGap + pill + Self.theme.minTouchTarget + 2 * Self.theme.margin
                for width in Self.widths + [1000] where abs(needed - width) > 1 {
                    let (title, words) = try Self.drawn(state, width: width, size: size)
                    let isBeside: Bool = abs(words.frame.midY - title.frame.midY) < 4
                    #expect(isBeside == (needed < width), "\(state) at \(width), \(size): needs \(needed)")
                    if !isBeside { #expect(words.frame.minY >= title.frame.maxY - 8, "\(state) at \(width), \(size)") }
                    if isBeside { beside.insert("\(state) \(width) \(size)") } else { under.insert("\(state) \(width) \(size)") }
                }
            }
        }
        #expect(beside.contains("connected 375.0 large") && beside.contains("iCloudUnavailable 420.0 large"))
        #expect(under.contains("iCloudUnavailable 320.0 large"), "a small screen, at the default text size")
        #expect(under.contains("iCloudUnavailable 420.0 xxxLarge"), "below the accessibility sizes")
        #expect(beside.contains("iCloudUnavailable 1000.0 accessibility5"), "at the largest, where there is room")
    }

    /// The least of the pill's sizes under the name fits every state's words
    /// between the margins of the narrowest screen, 320 points; at the
    /// largest text size they would not (#392).
    @Test func everyStatesPillFitsUnderTheName() {
        let room: CGFloat = 320 - 2 * Self.theme.margin
        for state in ConnectionState.allCases {
            let least: CGFloat = Self.width(ConnectionPill(state: state), at: .xxxLarge)
            #expect(least > 0 && least <= room, "\(state): \(least)")
        }
        #expect(Self.width(ConnectionPill(state: .iCloudUnavailable), at: .accessibility5) > room, "vacuity: the text size counts")
    }

    // MARK: Every state shows its icon and words

    /// How many pixels of `picture` are `rgb`, inside its frame if any.
    static func count(_ rgb: UInt32, in picture: Picture, inset: Int) -> Int {
        (inset..<(picture.height - inset)).reduce(0) { sum, y in
            sum + picture.count(rgb, x: inset..<(picture.width - inset), y: y, slack: 6)
        }
    }

    /// As drawn: each state's glyph in its color and its words in theirs. A
    /// nominal one is a quiet line with nothing behind it; any other stands
    /// in a box framed in its severity's color, all the way round.
    @Test(arguments: ConnectionState.allCases, PaletteLint.schemes)
    func eachStateShowsItsGlyphAndWords(_ state: ConnectionState, _ scheme: ColorScheme) throws {
        let picture = try #require(TextProbe.picture(ConnectionPill(state: state), width: 400, scheme: scheme, scale: 2))
        func hex(_ color: Color) -> UInt32 { PaletteLint.SRGB(color, scheme).hex }
        let quiet: Bool = state.line.severity == .nominal
        let glyph: UInt32 = hex(quiet ? Self.theme.accent : Self.theme.tint(for: state.line.severity))
        let words: UInt32 = hex(quiet ? Self.theme.inkSecondary : Self.theme.ink)
        #expect(Self.count(glyph, in: picture, inset: 6) > 60, "\(state): no glyph")
        #expect(Self.count(words, in: picture, inset: 6) > 60, "\(state): no words")
        let above: [Int] = [1, picture.height - 2]
        if quiet {
            #expect(above.allSatisfy { y in (0..<picture.width).allSatisfy { picture.alpha($0, y) == 0 } }, "\(state): something behind it")
        } else {
            #expect(above.allSatisfy { picture.count(glyph, x: 0..<picture.width, y: $0, slack: 6) == picture.width }, "\(state): no frame")
            let sides: [Int] = [1, picture.width - 2]
            #expect(sides.allSatisfy { x in (0..<picture.height).allSatisfy { picture.isNear(glyph, x, $0, slack: 6) } }, "\(state): no frame")
        }
    }

    // MARK: The gear

    /// The touch target's size at every text size, its glyph inside it.
    @Test(arguments: DynamicTypeSize.allCases)
    func theGearIsATouchTarget(_ size: DynamicTypeSize) throws {
        let side: CGFloat = Self.theme.minTouchTarget
        let fitted = UIHostingController(rootView: SettingsGearButton(action: {}).environment(\.dynamicTypeSize, size))
            .sizeThatFits(in: CGSize(width: 400, height: 400))
        #expect(fitted == CGSize(width: side, height: side) && side >= 44)
        let picture = try #require(TextProbe.picture(SettingsGearButton(action: {}), width: side, size: size))
        let inked: [Int] = picture.inkedRows
        #expect(try #require(inked.first) > 0 && #require(inked.last) < picture.height - 1, "the glyph is cut")
    }

    // MARK: It stays, and covers nothing

    static let small = CGSize(width: 375, height: 667)

    /// Where the header's lower edge stands in the window.
    static func bottom(of state: ConnectionState, at text: DynamicTypeSize = .large, in live: LiveView) -> CGFloat {
        live.view.safeAreaInsets.top + UIHostingController(rootView: header(state).environment(\.dynamicTypeSize, text))
            .sizeThatFits(in: CGSize(width: live.window.bounds.width, height: 4000)).height
    }

    /// Scrolled or not, in the calm state and in one that is not, the same
    /// header stands at the top.
    @Test(arguments: [ConnectionState.connected, .iCloudUnavailable])
    func theHeaderStaysWhileTheListScrolls(_ state: ConnectionState) async throws {
        let screen = ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: state, fetch: .fetched)
        let live = try LiveView(screen, size: Self.small)
        defer { live.close() }
        let list = try #require(live.scrollView)
        let bottom = Int((Self.bottom(of: state, in: live) * live.scale).rounded())
        let line: Int = bottom - Int(Self.theme.borderWidth * live.scale) - 2
        let rest = try await live.picture()
        list.setContentOffset(CGPoint(x: 0, y: 260), animated: false)
        let moved = try await live.picture(after: .milliseconds(300))
        #expect(rest.looksLike(moved, in: 0..<line), "the header moved, or something shows through it")
        #expect(!rest.looksLike(moved, in: (bottom + 8)..<rest.height), "vacuity: the list moved")
        // Its name and its state are really there.
        let ink: UInt32 = PaletteLint.SRGB(Self.theme.ink, .light).hex
        #expect(moved.rows(holding: ink, atLeast: 8, in: 0..<line).count > 20)
    }

    /// The list starts where the header ends, in every state, at the default
    /// and the largest text size, and is cut there: scrolled as far as it
    /// goes, no part of it lies under the name, the state or the gear, where
    /// it could take their touch or VoiceOver's focus.
    @Test(arguments: ConnectionState.allCases, [DynamicTypeSize.large, .accessibility5])
    func theListStandsBelowTheHeader(_ state: ConnectionState, _ text: DynamicTypeSize) async throws {
        let screen = ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: state, fetch: .fetched)
        let live = try LiveView(screen, size: Self.small, text: text)
        defer { live.close() }
        try await live.run()
        let list = try #require(live.scrollView)
        let bottom: CGFloat = Self.bottom(of: state, at: text, in: live)
        #expect(bottom >= live.view.safeAreaInsets.top + Self.theme.minTouchTarget, "vacuity: the gear is above it")
        #expect(abs(list.contentOffset.y) <= 1 && abs(list.adjustedContentInset.top) <= 1, "at rest its first line is at its edge")
        let far: CGFloat = list.contentSize.height - list.bounds.height
        #expect(far > 260, "vacuity: it scrolls")
        for offset in [0, 10, 150, 260, far] {
            list.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            try await live.run(for: .milliseconds(20))
            let frame: CGRect = list.convert(list.bounds, to: live.window)
            #expect(abs(frame.minY - bottom) <= 1, "\(offset): it starts at \(frame.minY), the header ends at \(bottom)")
            #expect(list.clipsToBounds, "what has scrolled away is cut at its edge")
        }
    }

    /// The header's line, in each place the list can be: none at rest and
    /// none while it is pulled down; from two points on, the whole width.
    /// The same on an empty screen at the largest text, which scrolls little.
    @Test(arguments: [false, true])
    func theLineComesWithTheFirstScroll(_ empty: Bool) async throws {
        let state: ConnectionState = .connected
        let text: DynamicTypeSize = empty ? .accessibility5 : .large
        let screen = ReceiverScreen(alerts: empty ? [] : FixtureSet.populated.alerts(now: .now), connection: state, fetch: .fetched)
        let live = try LiveView(screen, size: Self.small, text: text)
        defer { live.close() }
        try await live.run()
        let list = try #require(live.scrollView)
        #expect(list.contentSize.height - list.bounds.height >= 10, "vacuity: a finger can scroll it that far")
        let bottom = Int((Self.bottom(of: state, at: text, in: live) * live.scale).rounded())
        let under: Range<Int> = (bottom - Int(Self.theme.borderWidth * live.scale) - 2)..<(bottom + 2)
        let hairline: UInt32 = PaletteLint.SRGB(Self.theme.hairline, .light).hex
        for (offset, isThere) in [(0, false), (2, true), (10, true), (60, true), (0, false), (-60, false), (10, true)] as [(CGFloat, Bool)] {
            list.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            let picture = try await live.picture(after: .milliseconds(200))
            let lines: Int = picture.rows(holding: hairline, atLeast: picture.width - 2, in: under).count
            #expect(isThere ? lines > 2 : lines == 0, "at \(offset): \(lines) rows of a line")
        }
    }

    // MARK: VoiceOver

    /// The name, then the state, then Settings, on either layout; the gear
    /// is read by its name.
    static let spoken: [String] = [
        ".accessibilityElement(children: .contain)",
        ".accessibilityAddTraits(.isHeader) .accessibilitySortPriority(2) }",
        "ConnectionPill(state: connection).accessibilitySortPriority(1) settings }",
        "fittedPill.accessibilitySortPriority(1)",
    ]

    static func spokenFailures(header: String, gear: String) -> [String] {
        let code = SettingsReachabilityTests.flat(header)
        var failures = spoken.filter { !code.contains($0) }.map { "missing: \($0)" }
        if !SettingsReachabilityTests.flat(gear).contains(".buttonStyle(.plain) .accessibilityLabel(SettingsScreen.title)") {
            failures.append("the gear has no name")
        }
        return failures
    }

    @Test func voiceOverReadsTheNameTheStateAndSettings() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let header = try #require(app.first { $0.path == SettingsReachabilityTests.headerFile }).text
        let gear = try #require(app.first { $0.path == "\(CloudKitStructureTests.appDir)/Screen/SettingsGearButton.swift" }).text
        #expect(Self.spokenFailures(header: header, gear: gear).isEmpty, "\(Self.spokenFailures(header: header, gear: gear))")
        let mutants = [
            (header.replacingOccurrences(of: "fittedPill.accessibilitySortPriority(1)", with: "fittedPill"), gear),
            (header.replacingOccurrences(of: "            .accessibilitySortPriority(2)\n", with: ""), gear),
            (header, gear.replacingOccurrences(of: "        .accessibilityLabel(SettingsScreen.title)\n", with: "")),
        ]
        for (mutantHeader, mutantGear) in mutants {
            #expect(mutantHeader != header || mutantGear != gear, "a mutation did not apply")
            #expect(!Self.spokenFailures(header: mutantHeader, gear: mutantGear).isEmpty)
        }
    }
}
