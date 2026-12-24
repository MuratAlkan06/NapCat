import CoreGraphics
@testable import NapCatPhone
import SwiftUI
import Testing

/// The theme seam: the owner's pick, Pixel Nap, as one complete `Theme` value.
@Suite struct ThemeTests {
    @Test func pixelNapIsTheOnlyStyle() {
        #expect(ThemeID.allCases == [.pixelNap])
        #expect(ThemeID.fallback == .pixelNap)
        #expect(ThemeID.pixelNap.theme.id == .pixelNap)
    }

    /// Charter: the entrance spring stays at or under 0.3 s.
    @Test(arguments: ThemeID.allCases)
    func theEntranceSpringIsAtMostThreeTenths(_ id: ThemeID) {
        let theme = id.theme
        #expect(theme.entranceDuration > 0 && theme.entranceDuration <= 0.3)
        #expect(theme.entranceBounce >= 0 && theme.entranceBounce < 0.3)
        #expect(theme.entranceOffset > 0)
    }

    /// The owner's pick (#409): the menu bar's cat, large on the empty
    /// screen's floor, small on the first block of a list, and solid: his
    /// tint is opaque in both schemes, in every palette.
    @Test func theCatIsLargeOnTheFloorAndSmallOnTheShelf() {
        let theme = Theme.pixelNap
        #expect(theme.largeCatHeight == 212 && theme.smallCatHeight == 58)
        #expect(theme.floorWidth > theme.largeCatHeight, "the floor is wider than he is")
    }

    /// Not a watermark any more: solid, and seen (`PaletteLint` rule 4, on
    /// the painted color).
    @Test(arguments: PaletteID.allCases, [ColorScheme.light, .dark])
    func theCatIsSolidAndSeenInEachScheme(_ palette: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: palette)
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        #expect(theme.cat.resolve(in: environment).opacity == 1, "\(palette) \(scheme)")
        #expect(PaletteLint.catFailures(palette.colors, scheme).isEmpty)
    }

    /// Pixel Nap keeps an 8 pt rhythm: every spacing token is a multiple of 8.
    @Test func pixelNapSpacingIsOnTheEightPointRhythm() {
        let theme = Theme.pixelNap
        let insets = theme.pillInsets
        let spacings: [CGFloat] = [theme.margin, theme.rowPadding, theme.rowGap, theme.innerGap, theme.sectionGap,
                                   insets.top, insets.leading, insets.bottom, insets.trailing]
        for spacing in spacings {
            #expect(spacing.truncatingRemainder(dividingBy: 8) == 0, "\(spacing) is off the 8 pt rhythm")
        }
        #expect(theme.cornerRadius == 0 && theme.pillCornerRadius == 0)
    }

    /// A tappable control is at least the HIG's 44 pt tall.
    @Test(arguments: ThemeID.allCases)
    func theTouchTargetMeetsTheHIG(_ id: ThemeID) {
        #expect(id.theme.minTouchTarget >= 44)
    }
}
