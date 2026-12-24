import SwiftUI

extension Theme {
    /// Pixel Nap in the default palette.
    static var pixelNap: Theme { pixelNap(palette: .fallback) }

    /// Pixel Nap: cream grounds, ink borders, square corners, monospaced
    /// labels and an 8 pt spacing rhythm. On the main screen the hard,
    /// blur-free shadow is only under what can be tapped. Dark mode is
    /// derived: warm charcoal grounds with cream ink. The menu bar's cat
    /// lives in it (#409), solid, on the list's first block or on the empty
    /// screen's floor line. Every color comes from `palette`; everything else
    /// is the same in every palette.
    static func pixelNap(palette: PaletteID) -> Theme {
        let colors = palette.colors
        return Theme(
            id: .pixelNap,
            displayName: "Pixel Nap",
            palette: palette,
            ground: colors.ground.color,
            surface: colors.surface.color,
            ink: colors.ink.color,
            inkSecondary: colors.inkSecondary.color,
            accent: colors.accent.color,
            onAccent: colors.ground.color,
            hairline: colors.hairline.color,
            pillFill: colors.pillFill.color,
            divider: colors.divider.color,
            cat: colors.cat.color,
            warning: colors.warning.color,
            error: colors.error.color,
            titleFont: .system(.title, design: .monospaced, weight: .bold),
            sheetTitleFont: .system(.body, design: .monospaced, weight: .bold),
            shelfFont: .system(.subheadline, design: .monospaced, weight: .bold),
            bodyFont: .body,
            metaFont: .system(.footnote, design: .monospaced, weight: .bold),
            buttonFont: .system(.body, design: .monospaced, weight: .bold),
            noteFont: .system(.footnote, design: .monospaced, weight: .medium),
            detailFont: .subheadline,
            toolFont: .system(.title3, design: .monospaced, weight: .bold),
            projectFont: .title3,
            cardFont: .system(.body, design: .monospaced, weight: .bold),
            pillFont: .system(.footnote, design: .monospaced, weight: .bold),
            headlineFont: .system(.title3, design: .monospaced, weight: .bold),
            emptyFont: .body,
            barGlyphFont: .system(.title3, weight: .bold),
            codeFont: .system(.title, design: .monospaced),
            margin: 16,
            rowPadding: 16,
            rowGap: 16,
            innerGap: 8,
            sectionGap: 32,
            dividerWidth: 1,
            pillInsets: EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8),
            cornerRadius: 0,
            pillCornerRadius: 0,
            borderWidth: 2,
            hardShadow: 4,
            minTouchTarget: 44,
            tileSide: 44,
            sampleSide: 24,
            symbolVariant: .fill,
            symbolWeight: .bold,
            smallCatHeight: 58,
            largeCatHeight: 212,
            floorWidth: 300,
            entranceDuration: 0.25,
            entranceBounce: 0,
            entranceOffset: 8
        )
    }
}
