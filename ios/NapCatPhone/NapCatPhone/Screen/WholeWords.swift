import SwiftUI

/// Text that keeps its words whole: `content` at the owner's text size, or,
/// where a word of `text` would be wider there than the place it is given, at
/// the largest of these sizes that keeps each one whole. Where the owner's is
/// an accessibility size, none below `smallest` is tried. A word wider than
/// its place at every size tried wraps, at `smallest` or at the owner's size
/// where that is smaller: it is never cut short, and nothing is wider than
/// its place for it.
struct WholeWords<Content: View>: View {
    let text: String
    let font: Font
    var alignment: Alignment = .topLeading
    var smallest: DynamicTypeSize = .xSmall
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            whole
            whole(upTo: .accessibility4)
            whole(upTo: .accessibility3)
            whole(upTo: .accessibility2)
            whole(upTo: .accessibility1)
            whole(upTo: .xxxLarge)
            whole(upTo: .large)
            whole(upTo: .xSmall)
            // Taken where none of these fits, so it may be narrower than its
            // widest word.
            content.frame(maxWidth: .infinity, alignment: alignment)
                .dynamicTypeSize(...smallest)
        }
    }

    private func whole(upTo size: DynamicTypeSize) -> some View {
        whole.dynamicTypeSize(...(typeSize.isAccessibilitySize ? max(size, smallest) : size))
    }

    /// The content, as wide as the widest word at least: it wraps, so its own
    /// width would never tell a broken word.
    private var whole: some View {
        ZStack(alignment: alignment) {
            ForEach(Self.words(of: text), id: \.self) { word in
                Text(verbatim: word).font(font).fixedSize().hidden()
            }
            content.frame(idealWidth: 0, maxWidth: .infinity, alignment: alignment)
        }
    }

    /// What a line cannot break, each once: the text between its breakable
    /// spaces and break points (`AlertSentence.breakable`), and a hyphenated
    /// name's parts, each with its hyphen.
    nonisolated static func words(of text: String) -> [String] {
        var words: [String] = []
        var word = ""
        func end() {
            if !word.isEmpty && !words.contains(word) { words.append(word) }
            word = ""
        }
        for character in text {
            if character == " " || character == "\n" || character == AlertSentence.breakPoint { end(); continue }
            // A hyphen before a digit is no place to break.
            if word.last == "-" && character.isLetter { end() }
            word.append(character)
        }
        end()
        return words
    }
}

extension DynamicTypeSize {
    /// Where the owner's text size is an accessibility size, the smallest a
    /// text that holds a project's name is drawn at to keep its words whole:
    /// a longer name wraps there. It is the smallest one at which body text
    /// (40 pt) and a card's project (43 pt) are at least twice as large as at
    /// the default setting (17 and 20 pt).
    static let smallestWithAName: DynamicTypeSize = .accessibility3
}

extension Text {
    /// The same text, set in no language (ISO 639's "no linguistic
    /// content"). The system hyphenates by the language, and where a long
    /// name wraps it would draw a hyphen that is not in the name.
    func unhyphenated() -> Text {
        typesettingLanguage(Locale.Language(identifier: "zxx"))
    }
}
