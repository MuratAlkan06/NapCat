/// The repository's own committed art, bundled in place by project.yml
/// (never copied, never redrawn here).
enum RepoArt {
    /// How many drawings art/idle holds: the menu bar cat (#406) licking his
    /// paw (0 to 4), letting it down (5 to 11) and sitting upright (12 to
    /// 16). The folder is bundled whole, as it is, so the phone's cat is the
    /// Mac's, drawing for drawing.
    static let idleCount = 17

    /// One of them, by its number.
    static func idle(_ number: Int) -> String {
        number < 10 ? "idle/idle0\(number)" : "idle/idle\(number)"
    }

    /// The part of a drawing's height below the soles of his paws: what is
    /// taken off under him, so he stands on a line and not above it.
    static let belowPaws = 8.0 / 640
}
