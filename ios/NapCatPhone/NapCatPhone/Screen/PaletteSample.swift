import SwiftUI

/// A palette's colors beside its name: its ground, its card and its accent,
/// as they are in the current light or dark appearance. It grows with the
/// text, up to the first accessibility size. Decoration: VoiceOver reads the
/// name alone.
struct PaletteSample: View {
    let palette: PaletteID

    @Environment(\.theme) private var theme

    var body: some View {
        Square(side: theme.sampleSide, border: theme.borderWidth, line: theme.hairline, colors: palette.colors)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityHidden(true)
    }

    private struct Square: View {
        let side: CGFloat
        let border: CGFloat
        let line: Color
        let colors: Palette

        @ScaledMetric(relativeTo: .body) private var growth: CGFloat = 1

        var body: some View {
            let whole: CGFloat = side * growth
            let half: CGFloat = whole / 2
            ZStack(alignment: .bottomTrailing) {
                colors.ground.color
                colors.surface.color.frame(height: half)
                colors.accent.color.frame(width: half, height: half)
            }
            .frame(width: whole, height: whole)
            .overlay { Rectangle().strokeBorder(line, lineWidth: border) }
        }
    }
}
