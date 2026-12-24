import SwiftUI

/// Text that keeps its words whole: `content` at the owner's text size, or,
/// where a word of `text` would be wider there than the place it is given, at
/// the largest of these sizes that keeps each one whole. A word wider than
/// that at the smallest of them wraps there: it is never cut short, and
/// nothing is wider than its place for it.
struct WholeWords<Content: View>: View {
    let text: String
    let font: Font
    var alignment: Alignment = .topLeading
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            whole
            whole.dynamicTypeSize(...DynamicTypeSize.accessibility4)
            whole.dynamicTypeSize(...DynamicTypeSize.accessibility3)
            whole.dynamicTypeSize(...DynamicTypeSize.accessibility2)
            whole.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            whole.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            whole.dynamicTypeSize(...DynamicTypeSize.large)
            // Taken where none of these fits, so it may be narrower than its
            // widest word.
            content.frame(maxWidth: .infinity, alignment: alignment)
                .dynamicTypeSize(...DynamicTypeSize.xSmall)
        }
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
    /// spaces, and a hyphenated name's parts, each with its hyphen.
    nonisolated static func words(of text: String) -> [String] {
        var words: [String] = []
        var word = ""
        func end() {
            if !word.isEmpty && !words.contains(word) { words.append(word) }
            word = ""
        }
        for character in text {
            if character == " " || character == "\n" { end(); continue }
            // A hyphen before a digit is no place to break.
            if word.last == "-" && character.isLetter { end() }
            word.append(character)
        }
        end()
        return words
    }
}
