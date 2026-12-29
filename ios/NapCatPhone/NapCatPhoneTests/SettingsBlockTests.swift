import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// Settings on the main screen's blocks (#413): the system's form, whose rows
/// stand on a bordered ground, with its names, its footers and its touches;
/// and the palettes' samples.
@MainActor @Suite struct SettingsBlockTests {
    nonisolated static let theme = ThemeID.fallback.theme

    // MARK: As it is written

    /// Appearance goes last but above About; the others keep their order, so
    /// "Mac above" is still said under Pairing. The form is the system's own,
    /// and so are its style, its rows, its switches and its picker.
    static let order = "Form { notificationsSection if let pairing { pairingSection(pairing) approvalsSection(pairing.health()) } "
        + "if let pairing { repliesSection(pairing.health()) } if let stop { stopSection(stop) } appearance about } .holdsBlocks(in: theme) "
    static let option = "HStack(spacing: theme.innerGap * 2) { PaletteSample(palette: option) Text(option.displayName) .foregroundStyle(theme.ink) } .tag(option)"
    /// The picker's rows as the picker makes them, each on its ground.
    static let palettes = "Group(subviews: palettes) { rows in ForEach(rows) { row in "
        + "row.blockRow(isFirst: row.id == rows.first?.id, isLast: row.id == rows.last?.id, in: theme) } }"
    /// The stop's outcome, as the sheets draw one.
    static let outcome = "if let line = Self.stopLine(stop.phase) { CaptionLine(line: line) .outcomeLines() .besideBlock(.bottom, in: theme) }"
    /// At the accessibility text sizes a link's glyph is under its words.
    static let links = ".environment(\\.stacksGlyphs, typeSize.isAccessibilitySize)"
    /// All that a block may be made of: what a row stands on and the space
    /// around it.
    static let blockWords: Set<String> = ["listRowBackground", "listRowInsets", "listRowSeparator", "listSectionSpacing"]
    /// What would draw a row, or change what a touch does.
    static let ownRows = #"\b(?:formStyle|FormStyle|listStyle|List|toggleStyle|buttonStyle|contentShape|allowsHitTesting|onTapGesture|gesture|highPriorityGesture|simultaneousGesture|Button|Toggle|section)\b"#

    static func failures(screen: String, block: String, sample: String) -> [String] {
        var failures: [String] = [order, option, palettes, outcome, links].filter { !screen.contains($0) }.map { "Settings lost '\($0)'" }
        if CloudKitStructureTests.hits(#"\b(?:formStyle|listStyle|toggleStyle|listRow\w+|allowsHitTesting|contentShape|onTapGesture)\b"#, in: screen) {
            failures.append("a form, a row or a switch that is not the system's")
        }
        if CloudKitStructureTests.hits(ownRows, in: block) { failures.append("a block that draws a row or takes a touch") }
        let words: Set<String> = Set(block.matches(of: #/\blist\w+/#).map { String($0.output) })
        if words != blockWords { failures.append("a block made of \(words)") }
        if !sample.contains("colors: palette.colors) .dynamicTypeSize(...DynamicTypeSize.accessibility1) .accessibilityHidden(true) }") {
            failures.append("VoiceOver reads a palette's name, not its sample")
        }
        return failures
    }

    @Test func settingsKeepsItsOrderItsFormAndItsSwitches() throws {
        let screen = try SheetLookTests.flat("Settings/SettingsScreen.swift"), block = try SheetLookTests.flat("Screen/BlockRow.swift")
        let sample = try SheetLookTests.flat("Screen/PaletteSample.swift")
        #expect(Self.failures(screen: screen, block: block, sample: sample).isEmpty, "\(Self.failures(screen: screen, block: block, sample: sample))")
        for (old, new) in [("appearance about }", "about appearance }"), ("Form { notificationsSection", "Form { appearance notificationsSection"),
                           ("PaletteSample(palette: option) ", ""), (" .tag(option)", " .tag(option) .listRowBackground(theme.surface)"),
                           (" .holdsBlocks(in: theme) ", " .holdsBlocks(in: theme) .formStyle(.columns) "), (" .outcomeLines()", ""),
                           (".environment(\\.stacksGlyphs, typeSize.isAccessibilitySize)", "")] {
            let mutant = screen.replacingOccurrences(of: old, with: new)
            #expect(mutant != screen && !Self.failures(screen: mutant, block: block, sample: sample).isEmpty, "\(old)")
        }
        for new in ["struct Spare: FormStyle {}", ".allowsHitTesting(false)", ".listRowHoverEffectDisabled()"] {
            #expect(!Self.failures(screen: screen, block: block + " " + new, sample: sample).isEmpty, "\(new)")
        }
        let spoken = sample.replacingOccurrences(of: " .accessibilityHidden(true)", with: "")
        #expect(spoken != sample && !Self.failures(screen: screen, block: block, sample: spoken).isEmpty)
    }

    // MARK: On screen

    /// What the screen is handed, and what it hands back.
    @Observable final class Owner {
        var palette = PaletteID.nightGroom
        var approvals = false
        var replies = false
    }

    struct Host: View {
        @Bindable var owner: Owner
        let notifications: NotificationPermission
        let live: LivePairing
        let stop: RemoteStop

        var body: some View {
            SettingsScreen(palette: $owner.palette, notifications: notifications, pairing: live, replies: $owner.replies, stop: stop, approvals: $owner.approvals)
        }
    }

    struct Ending: StopWriter {
        let outcome: StopOutcome
        func stop() async -> StopOutcome { outcome }
    }

    static func settings(_ owner: Owner = Owner(), notifications: NotificationPermission = .on, paired: Bool = true, stop: RemoteStop? = nil) -> Host {
        let live = LivePairing.make(keyring: FixtureRequests.keyring(paired ? .pending : .unpaired), biometrics: ScriptedBiometricGate(), database: nil)
        return Host(owner: owner, notifications: notifications, live: live, stop: stop ?? RemoteStop(writer: Ending(outcome: .failed)))
    }

    /// The form's list once it is up, whole: the window is taller than it.
    static func list(in live: LiveView) throws -> UICollectionView {
        func first(_ view: UIView) -> UICollectionView? { (view as? UICollectionView) ?? view.subviews.lazy.compactMap(first).first }
        let list = try #require(first(live.view))
        #expect(list.contentSize.height + list.adjustedContentInset.top < list.bounds.height, "all of it in sight")
        return list
    }

    static func rows(of list: UICollectionView) -> [(path: IndexPath, frame: CGRect)] {
        list.visibleCells.compactMap { cell in list.indexPath(for: cell).map { ($0, cell.convert(cell.bounds, to: list.window)) } }.sorted { $0.0 < $1.0 }
    }

    /// Each section is one flat block with a frame all the way round, square
    /// at its corners, from one margin to the other, and a thin line between
    /// two rows.
    @Test(arguments: [CGFloat(375), 420]) func settingsIsDrawnInBlocks(_ width: CGFloat) async throws {
        let live = try LiveView(Self.settings(), size: CGSize(width: width, height: 2400))
        defer { live.close() }
        let picture = try await live.picture(after: .milliseconds(600))
        let scale = Int(live.scale)
        let (ink, line): (UInt32, UInt32) = (AlertRowTests.ink, AlertRowTests.line)
        let (left, right): (Int, Int) = (Int(Self.theme.margin) * scale, Int(width - Self.theme.margin) * scale)
        func runs(_ rows: [Int]) -> [ClosedRange<Int>] {
            rows.reduce(into: []) { found, y in
                if let last = found.last, last.upperBound == y - 1 { found[found.count - 1] = last.lowerBound...y } else { found.append(y...y) }
            }
        }
        let edges = runs((0..<picture.height).filter { picture.count(ink, x: left..<right, y: $0, slack: 6) >= right - left - 4 })
        #expect(edges.count == 14, "seven blocks, two edges each: \(edges)")
        #expect(edges.allSatisfy { abs($0.count - 2 * scale) <= 1 }, "a frame, and no shadow: \(edges)")
        try #require(edges.count == 14)
        let blocks = stride(from: 0, to: 14, by: 2).map { edges[$0].lowerBound...edges[$0 + 1].upperBound }
        var rows: [Int] = []
        for block in blocks {
            for x in [left + 1, right - 2] {
                let open = block.filter { !picture.isNear(ink, x, $0, slack: 40) }
                #expect(open.count <= 2, "the frame is whole at \(x): \(open)")
            }
            for x in [left + 2 * scale + 1, right - 2 * scale - 2] {
                #expect(block.filter { picture.isNear(ink, x, $0, slack: 40) }.count <= 4 * scale + 2, "a frame of one width, and no shadow at \(x)")
            }
            #expect(block.allSatisfy { !picture.isNear(ink, right + scale, $0, slack: 40) }, "no shadow beside it")
            let across: Int = right - left - 4 * scale - 4
            rows.append(runs(block.filter { picture.count(line, x: left..<right, y: $0, slack: 6) >= across }).count + 1)
        }
        // AMENDED (#442, deliberate): Pairing's Status over Pair with Mac (was:
        // one row).
        #expect(rows == [2, 2, 1, 1, 1, 3, 2], "the rows of each block")
        for (above, below) in zip(blocks, blocks.dropFirst()) {
            #expect(below.lowerBound - above.upperBound >= Int(Self.theme.sectionGap) * scale)
        }
        // The rows are where their block is drawn, and nowhere beside it.
        let list = try Self.list(in: live)
        for section in blocks.indices {
            let frames = Self.rows(of: list).filter { $0.path.section == section }.map(\.frame)
            let whole = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
            let block = blocks[section]
            #expect(abs(whole.minX - Self.theme.margin) <= 0.5 && abs(whole.maxX - (width - Self.theme.margin)) <= 0.5, "\(section): \(whole)")
            #expect(abs(whole.minY * CGFloat(scale) - CGFloat(block.lowerBound)) <= 2 && abs(whole.maxY * CGFloat(scale) - CGFloat(block.upperBound + 1)) <= 2, "\(section)")
        }
    }

    /// A row takes its touches from edge to edge of its block, a switch its
    /// own; the margin beside it takes none, and neither does the empty row
    /// at either end of a block, which has no height.
    @Test(arguments: [CGFloat(375), 420]) func aRowTakesItsTouchesAndTheMarginNone(_ width: CGFloat) async throws {
        let owner = Owner()
        let live = try LiveView(Self.settings(owner), size: CGSize(width: width, height: 2400))
        defer { live.close() }
        try await live.run(for: .milliseconds(400))
        let list = try Self.list(in: live)
        let delegate = try #require(list.delegate)
        func up(_ view: UIView?) -> [UIView] { Array(sequence(first: view, next: { $0?.superview }).prefix { $0 != nil }.compactMap { $0 }) }
        func touched(_ x: CGFloat, _ y: CGFloat) -> [UIView] { up(live.window.hitTest(CGPoint(x: x, y: y), with: nil)) }
        func cell(_ views: [UIView]) -> IndexPath? { views.lazy.compactMap { $0 as? UICollectionViewCell }.first.flatMap(list.indexPath) }
        func toggle(in view: UIView) -> UISwitch? { (view as? UISwitch) ?? view.subviews.lazy.compactMap(toggle).first }

        let every = Self.rows(of: list)
        let rows = every.filter { $0.frame.height > 0 }
        let all: Int = (0..<list.numberOfSections).reduce(0) { $0 + list.numberOfItems(inSection: $1) }
        // AMENDED (#442, deliberate): twelve, with Pairing's Status (was: eleven).
        #expect(rows.count == 12 && all == rows.count + 14, "twelve rows, and an empty one at each end of seven blocks")
        for (path, frame) in rows {
            #expect(frame.height >= Self.theme.minTouchTarget, "\(path)")
            for y in [frame.minY + 1, frame.midY, frame.maxY - 1] {
                for x in [Self.theme.margin + 1, 60, width / 2, width - 60, width - Self.theme.margin - 1] {
                    #expect(cell(touched(x, y)) == path, "\(path) at \(x) \(y)")
                }
                for x in [1, Self.theme.margin / 2, Self.theme.margin - 1, width - Self.theme.margin + 1, width - Self.theme.margin / 2, width - 1] {
                    let views = touched(x, y)
                    #expect(cell(views) == nil && views.contains(list), "beside \(path) at \(x)")
                }
            }
        }
        // What the list itself does with a touch: the rows that are buttons
        // answer it, the others and the empty ones do not.
        let answering = every.filter { delegate.collectionView?(list, shouldHighlightItemAt: $0.path) == true }.map(\.path)
        // AMENDED (#442, deliberate): Pair with Mac is its block's second row,
        // under Status, which answers no touch (was: the first).
        #expect(answering == [IndexPath(item: 2, section: 0), IndexPath(item: 2, section: 1), IndexPath(item: 1, section: 4)]
            + (1...3).map { IndexPath(item: $0, section: 5) } + [IndexPath(item: 2, section: 6)], "\(answering)")
        for (section, read) in [(2, \Owner.approvals), (3, \Owner.replies)] {
            let row = try #require(list.cellForItem(at: IndexPath(item: 1, section: section)))
            let toggle = try #require(toggle(in: row))
            let middle = toggle.convert(CGPoint(x: toggle.bounds.midX, y: toggle.bounds.midY), to: live.window)
            #expect(touched(middle.x, middle.y).contains(toggle), "the switch of \(section) takes its own touch")
            #expect(toggle.isEnabled && !owner[keyPath: read])
            toggle.setOn(true, animated: false)
            toggle.sendActions(for: .valueChanged)
            #expect(owner[keyPath: read])
        }
        for (item, palette) in PaletteID.allCases.enumerated().reversed() {
            delegate.collectionView?(list, performPrimaryActionForItemAt: IndexPath(item: item + 1, section: 5))
            try await live.run()
            #expect(owner.palette == palette)
        }
    }

    /// Every section's footer is drawn under its block, with its own words,
    /// paired and unpaired, notifications on and off.
    @Test(arguments: [CGFloat(375), 420]) func theFootersAreDrawn(_ width: CGFloat) async throws {
        for (paired, notifications) in [(true, NotificationPermission.on), (false, .off)] {
            let health = FixtureRequests.keyring(paired ? .pending : .unpaired).health()
            #expect(ApprovalsSwitch.isCommitted(health) == paired)
            // AMENDED (#442, deliberate): the pairing's for this health (was: one
            // for every phone).
            let words: [String?] = [notifications.detail, SettingsScreen.pairingFooter(.faceID, for: health), SettingsScreen.approvalsFooter(for: health),
                                    SettingsScreen.repliesFooter(for: health), SettingsScreen.stopFooter, SettingsScreen.paletteFooter, nil]
            let live = try LiveView(Self.settings(notifications: notifications, paired: paired), size: CGSize(width: width, height: 2400))
            defer { live.close() }
            let picture = try await live.picture(after: .milliseconds(400))
            for (section, words) in words.enumerated() {
                let drawn = try Self.footer(section, in: live, picture)
                guard let words else {
                    #expect(drawn.count(Self.theme.inkSecondary) == 0, "\(section): nothing to say")
                    continue
                }
                let alone = Text(words).font(Self.theme.detailFont).foregroundStyle(Self.theme.inkSecondary).background(Self.theme.ground)
                let want = try Self.whole(alone, width: width - 2 * Self.theme.margin, scale: live.scale)
                let (is_, was): (Int, Int) = (drawn.count(Self.theme.inkSecondary), want.count(Self.theme.inkSecondary))
                #expect(was > 500 && abs(is_ - was) <= was / 8, "\(section) \(words): \(is_) of \(was)")
                #expect(drawn.space >= 0 && drawn.space <= Self.theme.innerGap + 8, "\(section): right under its block, \(drawn.space)")
            }
        }
    }

    /// A part of a picture, and the space from its block to its first ink.
    struct Part {
        let picture: Picture
        let rows: Range<Int>, columns: Range<Int>
        var space: CGFloat = 0
        func count(_ color: Color) -> Int {
            let hex: UInt32 = PaletteLint.SRGB(color, .light).hex
            return rows.reduce(0) { $0 + picture.count(hex, x: columns, y: $1, slack: 40) }
        }
    }

    static func whole(_ view: some View, width: CGFloat, scale: CGFloat) throws -> Part {
        let picture = try #require(TextProbe.picture(view, width: width, scale: scale))
        return Part(picture: picture, rows: 0..<picture.height, columns: 0..<picture.width)
    }

    /// What is drawn between `section`'s block and the next section's name.
    static func footer(_ section: Int, in live: LiveView, _ picture: Picture) throws -> Part {
        let list = try list(in: live)
        let bottom: CGFloat = rows(of: list).filter { $0.path.section == section }.map(\.frame.maxY).max() ?? 0
        let names = list.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader).map { $0.convert($0.bounds, to: live.window).minY }.sorted()
        let end: CGFloat = names.first { $0 > bottom } ?? (bottom + 100)
        let rows: Range<Int> = Int(bottom * live.scale + 1)..<Int(end * live.scale)
        let margin = Int(theme.margin * live.scale)
        var part = Part(picture: picture, rows: rows, columns: (margin - 4)..<(picture.width - margin + 4))
        let ground: UInt32 = PaletteLint.SRGB(theme.ground, .light).hex
        let first = rows.first { picture.count(ground, x: part.columns, y: $0, slack: 6) < part.columns.count } ?? rows.lowerBound
        part.space = CGFloat(first) / live.scale - bottom
        return part
    }

    /// What a stop came to is drawn as the sheets draw an outcome: its words
    /// in the ink at the body's size, its larger glyph in its severity's
    /// color.
    @Test func aStopsOutcomeIsDrawnAsOne() async throws {
        for (outcome, phase) in [(StopOutcome.failed, RemoteStop.Phase.failed), (.unconfirmed, .unconfirmed), (.stopped, .stopped)] {
            let stop = RemoteStop(writer: Ending(outcome: outcome))
            _ = await stop.stop()
            let line = try #require(SettingsScreen.stopLine(phase))
            #expect(stop.phase == phase)
            let live = try LiveView(Self.settings(stop: stop), size: CGSize(width: 375, height: 2400))
            defer { live.close() }
            let picture = try await live.picture(after: .milliseconds(400))
            let drawn = try Self.footer(4, in: live, picture)
            func alone(_ view: some View) throws -> Part {
                try Self.whole(view.frame(maxWidth: .infinity, alignment: .leading).background(Self.theme.ground), width: 343, scale: live.scale)
            }
            let (want, quiet) = (try alone(CaptionLine(line: line).outcomeLines()), try alone(CaptionLine(line: line)))
            var colors: [Color] = [Self.theme.ink]
            if line.severity == .error { colors.append(Self.theme.error) }
            if line.severity == .warning { colors.append(Self.theme.warning) }
            for color in colors {
                let (is_, was): (Int, Int) = (drawn.count(color), want.count(color))
                #expect(was > 500 && abs(is_ - was) <= was / 8 && quiet.count(color) < was * 3 / 4, "\(line.text): \(is_) of \(was)")
            }
            #expect(drawn.count(Self.theme.inkSecondary) < quiet.count(Self.theme.inkSecondary) / 3, "\(line.text)")
        }
    }

    /// No word of a row that leaves the app is broken, at any text size, on
    /// either iPhone: at the accessibility sizes its glyph stands under it, at
    /// the row's leading edge, and the words have the whole row.
    @Test(arguments: DynamicTypeSize.allCases) func noWordOfALinkIsBroken(_ size: DynamicTypeSize) throws {
        for words in [NotificationPermission.openAction, NotificationPermission.turnOnAction, SettingsScreen.siteLabel] {
            for sheet in AlertRowTests.widths {
                let width: CGFloat = sheet - 2 * Self.theme.rowPadding
                let link = LinkOutLabel(title: words).environment(\.stacksGlyphs, size.isAccessibilitySize)
                let text = try #require(TextProbe.read(link, width: width, size: size).last)
                #expect(text.broken(in: words).isEmpty, "\(width) \(words): \(text.broken(in: words))")
                #expect((text.lines.flatMap { $0 }.max() ?? 0) + 1 == words.utf16.count, "\(width) \(words): cut")
                #expect(text.frame.maxX <= width + 1, "\(width) \(words)")
                guard size.isAccessibilitySize else { continue }
                #expect(text.frame.minX <= 1, "\(width) \(words): \(text.frame)")
                let picture = try #require(TextProbe.picture(link, width: width, size: size))
                let under: [Int] = picture.inkedRows.filter { CGFloat($0) > text.frame.maxY }
                #expect(under.count >= 12, "\(width) \(words): the glyph under the words")
                let first: Int = under.compactMap { y in (0..<picture.width).first { picture.alpha($0, y) > 127 } }.min() ?? .max
                #expect(first <= 16, "\(width) \(words): the glyph starts at \(first)")
            }
        }
        if size == .accessibility5 {
            let beside = try #require(TextProbe.read(LinkOutLabel(title: NotificationPermission.openAction), width: 311, size: size).last)
            #expect(beside.broken(in: NotificationPermission.openAction) == ["Notification"], "vacuity: beside its glyph it is broken")
        }
    }

    // MARK: The samples

    /// A sample shows its palette's ground, card and accent, light and dark,
    /// whatever palette the screen is in.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes) func aSampleShowsItsPalettesColors(_ palette: PaletteID, _ scheme: ColorScheme) throws {
        let sample = PaletteSample(palette: palette).environment(\.theme, ThemeID.fallback.theme(palette: .deepCream))
        let picture = try #require(TextProbe.picture(sample, width: 200, scheme: scheme, scale: 2))
        #expect(picture.width == Int(Self.theme.sampleSide) * 2 && picture.height == picture.width)
        for (role, share) in [(PaletteLint.Role.ground, 3), (.surface, 7), (.accent, 7)] {
            let hex: UInt32 = PaletteLint.SRGB(role.token(in: palette.colors).color, scheme).hex
            let found: Int = (0..<picture.height).reduce(0) { $0 + picture.count(hex, x: 0..<picture.width, y: $1, slack: 1) }
            #expect(found >= picture.width * picture.height / share, "\(role): \(found)")
        }
    }
}
