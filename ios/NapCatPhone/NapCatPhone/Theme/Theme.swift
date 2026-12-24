import SwiftUI
import UIKit

/// The receiver's style. The owner picked Pixel Nap (#71); the other
/// variants were removed. The screen is written once against `Theme`, so a style is
/// nothing but a `Theme` value. Its colors come from a palette (`PaletteID`).
enum ThemeID: String, CaseIterable, Sendable {
    case pixelNap

    /// The style the screen uses.
    static let fallback: ThemeID = .pixelNap

    /// The style in the default palette.
    var theme: Theme { theme(palette: .fallback) }

    /// The style in `palette`.
    func theme(palette: PaletteID) -> Theme {
        switch self {
        case .pixelNap: return .pixelNap(palette: palette)
        }
    }
}

/// Every styling decision on the receiver screen. Views read ONLY these
/// tokens. No view hard-codes a color, font, spacing, surface, icon variant,
/// size of the cat or entrance curve.
struct Theme: Sendable {
    let id: ThemeID
    let displayName: String

    // MARK: Color (each adapts to light and dark)

    /// The palette the colors below come from.
    let palette: PaletteID
    /// The screen background.
    let ground: Color
    /// Card and pill fill.
    let surface: Color
    /// Primary text.
    let ink: Color
    /// Secondary text and timestamps.
    let inkSecondary: Color
    /// The one accent: tint, nominal glyphs, the waiting prompt's card.
    let accent: Color
    /// Text and glyphs on the accent.
    let onAccent: Color
    /// Card borders and hard shadows.
    let hairline: Color
    /// The connection pill's fill.
    let pillFill: Color
    /// The thin line between two rows of one block. It only parts what space
    /// and text already part, so it may be faint.
    let divider: Color
    /// The cat, solid, and the floor line he sits on, on the ground. Not
    /// fixed, so a test can draw him in a color nothing else has.
    var cat: Color
    /// Severity tints. Always paired with a glyph and text, never alone.
    let warning: Color
    let error: Color

    // MARK: Type

    let titleFont: Font
    /// A sheet's title, in its bar.
    let sheetTitleFont: Font
    /// The name over a block or a part of one: a day, Waiting, Command,
    /// Pairing.
    let shelfFont: Font
    let bodyFont: Font
    /// A short label in a card.
    let metaFont: Font
    /// A button's label (`RequestButtonStyle`).
    let buttonFont: Font
    /// What kind of alert a row is ("Session alert"), and when it came.
    let noteFont: Font
    /// Secondary explanatory text (the permission row's detail, a quiet line).
    let detailFont: Font
    /// The tool's name on a waiting prompt's card.
    let toolFont: Font
    /// The project's name on it.
    let projectFont: Font
    /// The words of a card that opens something.
    let cardFont: Font
    let pillFont: Font
    /// The empty screen's opening sentence.
    let headlineFont: Font
    /// What follows it.
    let emptyFont: Font
    /// The header's Settings glyph.
    let barGlyphFont: Font
    /// The pairing code to compare: the Mac's face (the system's
    /// monospaced, regular), so both devices draw it alike.
    let codeFont: Font

    // MARK: Surfaces and rhythm

    /// Horizontal screen margin.
    let margin: CGFloat
    /// Padding inside a card.
    let rowPadding: CGFloat
    /// Gap between cards / blocks.
    let rowGap: CGFloat
    /// Gap between elements inside a row.
    let innerGap: CGFloat
    /// The space between two blocks of the main screen or of Settings, over
    /// the next one's name.
    let sectionGap: CGFloat
    /// The height of the line between two rows.
    let dividerWidth: CGFloat
    let pillInsets: EdgeInsets
    let cornerRadius: CGFloat
    let pillCornerRadius: CGFloat
    let borderWidth: CGFloat
    /// Offset of a blur-free shadow; 0 = no shadow.
    let hardShadow: CGFloat
    /// The least height of a tappable control (the HIG's 44 pt).
    let minTouchTarget: CGFloat
    /// The side of the tile a waiting prompt's glyph stands in.
    let tileSide: CGFloat
    /// The side of the color sample beside a palette's name.
    let sampleSide: CGFloat

    // MARK: Icon family

    let symbolVariant: SymbolVariants
    let symbolWeight: Font.Weight

    // MARK: The cat

    /// Sitting on the first block of a list.
    let smallCatHeight: CGFloat
    /// On his floor line, on a screen with nothing else on it.
    let largeCatHeight: CGFloat
    /// The floor line's length.
    let floorWidth: CGFloat

    // MARK: Motion

    /// An arriving row's spring: duration (kept at or under 0.3 s) and
    /// bounce (0 = critically damped, the system's `.smooth`).
    let entranceDuration: TimeInterval
    let entranceBounce: Double
    /// How far a row rises while it fades in.
    let entranceOffset: CGFloat

    var entrance: Animation { .spring(duration: entranceDuration, bounce: entranceBounce) }

    /// A severity's tint. Nominal and info share the secondary ink, as on
    /// the Mac panel.
    func tint(for severity: PhoneSeverity) -> Color {
        switch severity {
        case .nominal, .info: return inkSecondary
        case .warning: return warning
        case .error: return error
        }
    }
}

extension EnvironmentValues {
    @Entry var theme: Theme = ThemeID.fallback.theme
}

extension Color {
    /// A color that follows the interface style: sRGB `0xRRGGBB` per mode.
    init(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(rgb: dark, alpha: darkAlpha)
                : UIColor(rgb: light, alpha: lightAlpha)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: alpha)
    }
}
