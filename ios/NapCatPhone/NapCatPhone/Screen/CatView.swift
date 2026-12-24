import SwiftUI
import UIKit

/// The cat of the Mac's menu bar (art/idle), the whole drawing in the
/// theme's one tint, his paws on the lower edge of his box. He sits; asked
/// to, he grooms once and sits again: one turn of the menu bar's own order,
/// at its rate, from the sit back to the sit. Then nothing runs. Under
/// Reduce Motion he only sits. Decoration: VoiceOver never meets him, and a
/// touch goes through him.
struct CatView: View {
    /// The upright sit he starts from and comes to rest in.
    nonisolated static let seated = RepoArt.idleCount - 1
    /// The turn: the paw goes up by every second drawing, then all of them.
    nonisolated static let turn: [Int] = [seated, 15, 13, 11, 9, 7, 5] + Array(0...seated)
    /// How long each drawing stays: three a second.
    nonisolated static let step: Duration = .seconds(1.0 / 3)

    /// Whether he moves at all.
    nonisolated static func moves(grooms: Bool, reduceMotion: Bool) -> Bool { grooms && !reduceMotion }

    /// Shows the turn's drawings one after the other, `pause` after each,
    /// and returns: at the end, or at once when it is cancelled.
    static func groom(pause: () async throws -> Void, show: (Int) -> Void) async {
        for drawing in turn {
            show(drawing)
            do { try await pause() } catch { return }
        }
    }

    let height: CGFloat
    var grooms = false
    /// Told once he has groomed, or was stopped at it.
    var groomed: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawing = Self.seated

    var body: some View {
        let moves = Self.moves(grooms: grooms, reduceMotion: reduceMotion)
        Image(repoArt: RepoArt.idle(moves ? drawing : Self.seated))
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: height, height: height)
            .padding(.bottom, -height * RepoArt.belowPaws)
            .foregroundStyle(theme.cat)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .task(id: moves) {
                drawing = Self.seated
                guard moves else { return }
                await Self.groom(pause: { try await Task.sleep(for: Self.step) }, show: { drawing = $0 })
                groomed()
            }
    }
}

/// The cat, large, on a drawn floor line: a screen with nothing on it.
struct CatOnTheFloor: View {
    var grooms = false
    var groomed: () -> Void = {}

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            CatView(height: theme.largeCatHeight, grooms: grooms, groomed: groomed)
            Rectangle()
                .fill(theme.cat)
                .frame(maxWidth: theme.floorWidth)
                .frame(height: theme.borderWidth)
        }
        .accessibilityHidden(true)
    }
}

/// The band over a block or card: its name, if it has one, and on the
/// screen's first one the cat, who reaches down over the space between the
/// two to sit on its top edge. It knows nothing else about what stands there.
struct Shelf: View {
    var name: String?
    /// Whether the cat sits here.
    let holdsCat: Bool
    var grooms = false
    var groomed: () -> Void = {}

    @Environment(\.theme) private var theme

    var body: some View {
        if name != nil || holdsCat {
            HStack(alignment: .bottom, spacing: theme.innerGap) {
                if let name {
                    WholeWords(text: name, font: theme.shelfFont) {
                        Text(verbatim: name)
                            .font(theme.shelfFont)
                            .foregroundStyle(theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            // VoiceOver reads it with plain spaces.
                            .accessibilityLabel(name.replacingOccurrences(of: "\u{A0}", with: " "))
                            .accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 0)
                }
                if holdsCat {
                    CatView(height: theme.smallCatHeight, grooms: grooms, groomed: groomed)
                        .padding(.trailing, theme.rowPadding)
                        .padding(.bottom, -theme.innerGap)
                }
            }
        }
    }
}

extension Image {
    /// The repository's art is bundled as loose PNGs (no asset catalog), which
    /// `UIImage(named:)` resolves and SwiftUI's `Image(_:)` does not.
    init(repoArt name: String) {
        self.init(uiImage: UIImage(named: name) ?? UIImage())
    }
}
