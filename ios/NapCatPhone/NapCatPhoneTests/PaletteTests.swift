@testable import NapCatPhone
import SwiftUI
import Testing

/// The palettes: three, Night Groom by default, each a set of colors and
/// nothing else. The values are the owner-reviewed variant pass's (#92).
@Suite struct PaletteTests {
    @Test func theThreePalettesAreOfferedInOrder() {
        #expect(PaletteID.allCases == [.nightGroom, .deepCream, .neutral])
        #expect(PaletteID.allCases.map(\.displayName) == ["Night Groom", "Deep Cream", "Neutral"])
    }

    @Test func nightGroomIsTheDefault() {
        #expect(PaletteID.fallback == .nightGroom)
        #expect(ThemeID.fallback.theme.palette == .nightGroom)
        #expect(Theme.pixelNap.palette == .nightGroom)
        #expect(EnvironmentValues().theme.palette == .nightGroom)
    }

    @Test(arguments: PaletteID.allCases)
    func eachThemeCarriesItsPalette(_ palette: PaletteID) {
        #expect(ThemeID.fallback.theme(palette: palette).palette == palette)
    }

    /// Night Groom is the color block that shipped before palettes existed,
    /// unchanged, with the cat in the ink (#409; he was a faint watermark) and
    /// the line between two rows (#411).
    @Test func nightGroomKeepsTheShippedColors() {
        #expect(Palette.nightGroom == Palette(
            ground: ColorToken(light: 0xFBFAF7, dark: 0x1A1917),
            surface: ColorToken(light: 0xF1EFE9, dark: 0x272521),
            ink: ColorToken(light: 0x23211D, dark: 0xECE9E3),
            inkSecondary: ColorToken(light: 0x6B665C, dark: 0xADA79C),
            accent: ColorToken(light: 0x2C4896, dark: 0x7EA6EC),
            hairline: ColorToken(light: 0x23211D, dark: 0x8C867B),
            pillFill: ColorToken(light: 0xF1EFE9, dark: 0x272521),
            divider: ColorToken(light: 0xD0CEC8, dark: 0x43403C),
            cat: ColorToken(light: 0x23211D, dark: 0xECE9E3),
            warning: ColorToken(light: 0x8F5300, dark: 0xF2B35D),
            error: ColorToken(light: 0xB3261E, dark: 0xF2877C)
        ))
        #expect(Palette.nightGroom.cat == Palette.nightGroom.ink)
    }

    /// Deep Cream (variant pass ios 5 + ios 6, with the secondary-ink fix):
    /// grounds, cards, pill, the line on a card and light secondary ink change; every other
    /// token, the cat's included, is Night Groom's.
    @Test func deepCreamChangesOnlyItsListedTokens() {
        var expected = Palette.nightGroom
        expected.ground = ColorToken(light: 0xF7F2E8, dark: 0x1D1A15)
        expected.surface = ColorToken(light: 0xEDE7DA, dark: 0x2A2620)
        expected.pillFill = ColorToken(light: 0xEDE7DA, dark: 0x2A2620)
        expected.divider = ColorToken(light: 0xCDC7BC, dark: 0x45413B)
        expected.inkSecondary = ColorToken(light: 0x67625A, dark: 0xADA79C)
        #expect(Palette.deepCream == expected)
        #expect(Palette.deepCream.ink == Palette.nightGroom.ink)
        #expect(Palette.deepCream.accent == Palette.nightGroom.accent)
        #expect(Palette.deepCream.hairline == Palette.nightGroom.hairline)
        #expect(Palette.deepCream.warning == Palette.nightGroom.warning)
        #expect(Palette.deepCream.error == Palette.nightGroom.error)
    }

    /// Neutral: gray alone. Its grounds, cards, inks, lines and its cat are
    /// grays of its own in both modes; the accent and the severities are
    /// Night Groom's.
    /// AMENDED (#413): it had Night Groom's grounds and a gray cat in light
    /// mode only.
    @Test func neutralIsGrayAlone() {
        var expected = Palette.nightGroom
        expected.ground = ColorToken(light: 0xEEEEEE, dark: 0x222222)
        expected.surface = ColorToken(light: 0xE2E2E2, dark: 0x2F2F2F)
        expected.pillFill = expected.surface
        expected.ink = ColorToken(light: 0x1F1F1F, dark: 0xEDEDED)
        expected.inkSecondary = ColorToken(light: 0x5A5A5A, dark: 0xB0B0B0)
        expected.hairline = ColorToken(light: 0x1F1F1F, dark: 0x909090)
        expected.divider = ColorToken(light: 0xC2C2C2, dark: 0x4C4C4C)
        expected.cat = ColorToken(light: 0x606060, dark: 0xEDEDED)
        #expect(Palette.neutral == expected)
        for role in PaletteLint.Role.allCases where ![.accent, .warning, .error].contains(role) {
            let token = role.token(in: .neutral)
            for value in [token.light, token.dark] {
                #expect(value >> 16 == value & 0xFF && (value >> 8) & 0xFF == value & 0xFF, "\(role) \(String(value, radix: 16)) is no gray")
            }
        }
    }

    /// How far apart two colors look (CIE 1976, in L*a*b*): 1 is the least
    /// an eye can tell side by side, 2 and more is seen at a glance.
    static func distance(_ a: PaletteLint.SRGB, _ b: PaletteLint.SRGB) -> Double {
        func lab(_ color: PaletteLint.SRGB) -> [Double] {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            func bent(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
            let hex = color.hex
            let r = linear(Double(hex >> 16 & 0xFF) / 255), g = linear(Double(hex >> 8 & 0xFF) / 255), b = linear(Double(hex & 0xFF) / 255)
            let x: Double = bent((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
            let y: Double = bent(0.2126 * r + 0.7152 * g + 0.0722 * b)
            let z: Double = bent((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
            return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
        }
        return zip(lab(a), lab(b)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
    }

    /// Neutral's ground and its cards are seen to be its own, light and
    /// dark, beside either other palette's.
    @Test(arguments: PaletteLint.schemes) func neutralLooksLikeNoOther(_ scheme: ColorScheme) {
        func color(_ role: PaletteLint.Role, _ palette: Palette) -> PaletteLint.SRGB { PaletteLint.SRGB(role.token(in: palette).color, scheme) }
        for other in [Palette.nightGroom, .deepCream] {
            for role in [PaletteLint.Role.ground, .surface] {
                let apart: Double = Self.distance(color(role, .neutral), color(role, other))
                #expect(apart >= 4, "\(role): \(apart)")
            }
        }
        #expect(Self.distance(color(.ground, .neutral), color(.surface, .neutral)) >= 3, "a card is seen on its ground")
        var small = Palette.nightGroom
        small.cat.light = 0x606060
        #expect(Self.distance(color(.ground, small), color(.ground, .nightGroom)) < 1, "vacuity: Night Groom's own ground is no other")
    }

    @Test func thePalettesAreDistinct() {
        let palettes = PaletteID.allCases.map(\.colors)
        for (index, palette) in palettes.enumerated() {
            #expect(!palettes[(index + 1)...].contains(palette))
        }
    }

    /// A palette changes colors only: type, spacing, surfaces, icons, art
    /// and motion are the same in every palette.
    @Test(arguments: PaletteID.allCases)
    func aPaletteChangesColorsOnly(_ palette: PaletteID) {
        let base = ThemeID.fallback.theme
        let theme = ThemeID.fallback.theme(palette: palette)
        #expect(theme.id == base.id && theme.displayName == base.displayName)
        #expect([theme.titleFont, theme.sheetTitleFont, theme.shelfFont, theme.bodyFont, theme.metaFont, theme.buttonFont, theme.noteFont, theme.detailFont,
                 theme.toolFont, theme.projectFont, theme.cardFont, theme.pillFont, theme.headlineFont, theme.emptyFont, theme.barGlyphFont, theme.codeFont]
            == [base.titleFont, base.sheetTitleFont, base.shelfFont, base.bodyFont, base.metaFont, base.buttonFont, base.noteFont, base.detailFont,
                base.toolFont, base.projectFont, base.cardFont, base.pillFont, base.headlineFont, base.emptyFont, base.barGlyphFont, base.codeFont])
        #expect([theme.margin, theme.rowPadding, theme.rowGap, theme.innerGap, theme.cornerRadius,
                 theme.pillCornerRadius, theme.borderWidth, theme.hardShadow, theme.minTouchTarget, theme.entranceOffset]
            == [base.margin, base.rowPadding, base.rowGap, base.innerGap, base.cornerRadius,
                base.pillCornerRadius, base.borderWidth, base.hardShadow, base.minTouchTarget, base.entranceOffset])
        #expect([theme.sectionGap, theme.dividerWidth, theme.tileSide, theme.sampleSide]
            == [base.sectionGap, base.dividerWidth, base.tileSide, base.sampleSide])
        #expect(theme.pillInsets == base.pillInsets)
        #expect(theme.symbolVariant == base.symbolVariant && theme.symbolWeight == base.symbolWeight)
        #expect([theme.smallCatHeight, theme.largeCatHeight, theme.floorWidth]
            == [base.smallCatHeight, base.largeCatHeight, base.floorWidth])
        #expect(theme.entranceDuration == base.entranceDuration && theme.entranceBounce == base.entranceBounce)
    }
}
