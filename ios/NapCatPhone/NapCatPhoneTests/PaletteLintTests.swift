import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing

/// The color lints every palette passes in light and in dark mode (#92),
/// on the colors as SwiftUI resolves them:
///
/// 1. Opaque: every token has alpha 1, so the ratios below are the ones on
///    screen.
/// 2. Text: ink, secondary ink, accent, warning and error reach 4.5:1
///    (WCAG 1.4.3, AA) on the ground, a card and the pill, and so does what
///    is written on the accent (the waiting prompt's card).
/// 3. Borders: the hairline (card borders, the hard shadow, the header's
///    line) reaches 3:1 (WCAG 1.4.11) on the ground and on a card. The
///    pill's border is its severity's text color, so rule 2 holds it to
///    more than that. The line between two rows of a block only parts what
///    space and text part already: it is seen, and no more is asked of it.
/// 4. The cat: he and his floor line reach 3:1 on the ground, and so do his
///    eyes and lines, which are the ground seen through him. Nothing is
///    written over him (`CatViewTests`).
///
/// Contrast is the WCAG 2 ratio of relative luminances. Composites are
/// taken in gamma-encoded sRGB, as the variant pass measured them.
enum PaletteLint {
    static let textMinimum = 4.5
    static let borderMinimum = 3.0
    static let catMinimum = 3.0
    static let dividerMinimum = 1.2
    static let schemes: [ColorScheme] = [.light, .dark]

    enum Role: String, CaseIterable {
        case ground, surface, ink, inkSecondary, accent, hairline, pillFill, divider, cat, warning, error

        func token(in palette: Palette) -> ColorToken {
            switch self {
            case .ground: return palette.ground
            case .surface: return palette.surface
            case .ink: return palette.ink
            case .inkSecondary: return palette.inkSecondary
            case .accent: return palette.accent
            case .hairline: return palette.hairline
            case .pillFill: return palette.pillFill
            case .divider: return palette.divider
            case .cat: return palette.cat
            case .warning: return palette.warning
            case .error: return palette.error
            }
        }

        /// The color the views paint for this role.
        func color(in theme: Theme) -> Color {
            switch self {
            case .ground: return theme.ground
            case .surface: return theme.surface
            case .ink: return theme.ink
            case .inkSecondary: return theme.inkSecondary
            case .accent: return theme.accent
            case .hairline: return theme.hairline
            case .pillFill: return theme.pillFill
            case .divider: return theme.divider
            case .cat: return theme.cat
            case .warning: return theme.warning
            case .error: return theme.error
            }
        }
    }

    static let textRoles: [Role] = [.ink, .inkSecondary, .accent, .warning, .error]
    static let backgroundRoles: [Role] = [.ground, .surface, .pillFill]

    /// A resolved color: gamma-encoded sRGB components and opacity.
    struct SRGB: Equatable {
        var red: Double, green: Double, blue: Double, opacity: Double

        init(_ color: Color, _ scheme: ColorScheme) {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let resolved = color.resolve(in: environment)
            self.init(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue),
                      opacity: Double(resolved.opacity))
        }

        init(red: Double, green: Double, blue: Double, opacity: Double) {
            self.red = red; self.green = green; self.blue = blue; self.opacity = opacity
        }

        /// `0xRRGGBB`, each component rounded to 8 bits.
        var hex: UInt32 {
            [red, green, blue].reduce(0) { ($0 << 8) | UInt32((min(max($1, 0), 1) * 255).rounded()) }
        }

        /// WCAG 2 relative luminance.
        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// This color laid at `alpha` over an opaque `ground`.
        func over(_ ground: SRGB, alpha: Double) -> SRGB {
            func mix(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
            return SRGB(red: mix(red, ground.red), green: mix(green, ground.green), blue: mix(blue, ground.blue),
                        opacity: 1)
        }
    }

    static func contrast(_ a: SRGB, _ b: SRGB) -> Double {
        let (high, low) = a.luminance >= b.luminance ? (a.luminance, b.luminance) : (b.luminance, a.luminance)
        return (high + 0.05) / (low + 0.05)
    }

    static func name(_ scheme: ColorScheme) -> String { scheme == .dark ? "dark" : "light" }

    static func ratio(_ value: Double) -> String { String(format: "%.2f:1", value) }

    /// Rule 4 alone.
    static func catFailures(_ palette: Palette, _ scheme: ColorScheme) -> [String] {
        let value = contrast(SRGB(palette.cat.color, scheme), SRGB(palette.ground.color, scheme))
        guard value < catMinimum else { return [] }
        return ["\(name(scheme)) cat on ground \(ratio(value)) < \(ratio(catMinimum))"]
    }

    /// Every rule. Empty when the palette passes in `scheme`.
    static func failures(_ palette: Palette, _ scheme: ColorScheme) -> [String] {
        let mode = name(scheme)
        func color(_ role: Role) -> SRGB { SRGB(role.token(in: palette).color, scheme) }
        var failures: [String] = []
        for role in Role.allCases where color(role).opacity != 1 {
            failures.append("\(mode) \(role) is not opaque (\(color(role).opacity))")
        }
        for text in textRoles {
            for background in backgroundRoles {
                let value = contrast(color(text), color(background))
                if value < textMinimum {
                    failures.append("\(mode) \(text) on \(background) \(ratio(value)) < \(ratio(textMinimum))")
                }
            }
        }
        for background in [Role.ground, .surface] {
            let value = contrast(color(.hairline), color(background))
            if value < borderMinimum {
                failures.append("\(mode) hairline on \(background) \(ratio(value)) < \(ratio(borderMinimum))")
            }
        }
        let line = contrast(color(.divider), color(.surface))
        if line < dividerMinimum { failures.append("\(mode) divider on surface \(ratio(line)) < \(ratio(dividerMinimum))") }
        return failures + catFailures(palette, scheme)
    }
}

@Suite struct PaletteLintTests {
    /// The lints read the colors the views paint: each theme color resolves
    /// to its palette's token, and to that token's own half in each scheme
    /// (so the dark lint really sees dark colors).
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func theThemePaintsItsPalettesColors(_ id: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: id)
        for role in PaletteLint.Role.allCases {
            let token = role.token(in: id.colors)
            let painted = PaletteLint.SRGB(role.color(in: theme), scheme)
            #expect(painted == PaletteLint.SRGB(token.color, scheme), "\(id) \(role)")
            #expect(painted.hex == (scheme == .dark ? token.dark : token.light), "\(id) \(scheme) \(role)")
            let alpha = Float(scheme == .dark ? token.darkAlpha : token.lightAlpha)
            #expect(Float(painted.opacity) == alpha, "\(id) \(scheme) \(role)")
        }
    }

    /// What is written on the accent is the ground's color, so rule 2's
    /// accent on the ground is its contrast too.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func theAccentCarriesTheGroundsColor(_ id: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: id)
        let (on, accent) = (PaletteLint.SRGB(theme.onAccent, scheme), PaletteLint.SRGB(theme.accent, scheme))
        #expect(on == PaletteLint.SRGB(id.colors.ground.color, scheme))
        #expect(PaletteLint.contrast(on, accent) >= PaletteLint.textMinimum)
    }

    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func everyPalettePassesTheContrastLints(_ id: PaletteID, _ scheme: ColorScheme) {
        let failures = PaletteLint.failures(id.colors, scheme)
        #expect(failures.isEmpty, "\(id): \(failures)")
    }

    /// The fix Deep Cream carries: its light secondary ink keeps 4.91:1 on
    /// the deeper card (Night Groom's ink there would drop to 4.63:1).
    @Test func deepCreamsSecondaryInkKeepsItsMargin() {
        let card = PaletteLint.SRGB(Palette.deepCream.surface.color, .light)
        let fixed = PaletteLint.contrast(PaletteLint.SRGB(Palette.deepCream.inkSecondary.color, .light), card)
        let unfixed = PaletteLint.contrast(PaletteLint.SRGB(Palette.nightGroom.inkSecondary.color, .light), card)
        #expect(abs(fixed - 4.91) < 0.01, "\(fixed)")
        #expect(abs(unfixed - 4.63) < 0.01, "\(unfixed)")
    }

    /// Each rule can fail: a deliberately failing palette per rule, each
    /// a one-token change to Night Groom, trips that rule and only that one.
    @Test func eachRuleCatchesADeliberatelyFailingPalette() {
        func mutant(_ change: (inout Palette) -> Void) -> Palette {
            var palette = Palette.nightGroom
            change(&palette)
            return palette
        }
        // Rule 2: a washed-out secondary ink (2.59:1 on the card), light only.
        let pale = mutant { $0.inkSecondary.light = 0x9A958B }
        let paleFailures = PaletteLint.failures(pale, .light)
        #expect(paleFailures.count == 3 && paleFailures.allSatisfy { $0.hasPrefix("light inkSecondary on ") },
                "\(paleFailures)")
        #expect(PaletteLint.failures(pale, .dark).isEmpty)
        // Rule 3: a hairline that vanishes into the dark ground.
        let lost = PaletteLint.failures(mutant { $0.hairline.dark = 0x3A3732 }, .dark)
        #expect(lost.count == 2 && lost.allSatisfy { $0.hasPrefix("dark hairline on ") }, "\(lost)")
        let gone = PaletteLint.failures(mutant { $0.divider.light = 0xE8E6E0 }, .light)
        #expect(gone.count == 1 && gone[0].hasPrefix("light divider on surface 1.0"), "\(gone)")
        // Rule 4: a cat too pale to see (the sand he was drawn in, solid).
        let pallid = PaletteLint.failures(mutant { $0.cat.light = 0xD8C3A0 }, .light)
        #expect(pallid.count == 1 && pallid[0].hasPrefix("light cat on ground 1."), "\(pallid)")
        // Rule 1: a see-through card, and the watermark he was.
        let glass = PaletteLint.failures(mutant { $0.surface.lightAlpha = 0.5 }, .light)
        #expect(glass == ["light surface is not opaque (0.5)"], "\(glass)")
        let faint = PaletteLint.failures(mutant { $0.cat.darkAlpha = 0.5 }, .dark)
        #expect(faint == ["dark cat is not opaque (0.5)"], "\(faint)")
    }
}
