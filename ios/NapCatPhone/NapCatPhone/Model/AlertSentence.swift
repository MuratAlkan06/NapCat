/// How an alert's sentence shows on the phone: which glyph stands beside it,
/// and where its lines may break. The words are the Mac's, and VoiceOver
/// reads them exactly as they came.
enum AlertSentence {
    /// What a sentence is about, read from its opening. The Mac's openings
    /// are a closed set (`LidGuardPolicy.messageBody`); `AlertSentenceTests`
    /// holds these to its source text. The wire has no field for it, so a
    /// sentence that opens in any other way is just a message.
    enum Subject: CaseIterable, Sendable {
        /// One session finished, or several at once.
        case finished
        /// Claude waits: for an approval, or an input.
        case waiting
        /// Claude waits on a question of its own.
        case asking
        /// The Mac's connection came back.
        case reconnected
        /// Anything else.
        case message

        init(_ body: String) {
            /// Whole words only: the sentence ends there, or a space follows.
            func opens(_ words: String) -> Bool { body == words || body.hasPrefix(words + " ") }
            if opens("A Claude session finished") || Self.opensWithACount(of: "Claude sessions finished", body) {
                self = .finished
            } else if opens("Claude is waiting for you") {
                self = .waiting
            } else if opens("Claude is asking you a question") {
                self = .asking
            } else if opens("Connection was down") {
                self = .reconnected
            } else {
                self = .message
            }
        }

        /// "3 Claude sessions finished …": digits, then those words.
        private static func opensWithACount(of words: String, _ body: String) -> Bool {
            let count = body.prefix { $0.isASCII && $0.isNumber }
            let rest = body.dropFirst(count.count)
            return !count.isEmpty && (rest == " \(words)" || rest.hasPrefix(" \(words) "))
        }

        var symbol: String {
            switch self {
            case .finished: return "flag.checkered"
            case .waiting: return "ellipsis.bubble"
            case .asking: return "questionmark.bubble"
            case .reconnected: return "wifi.exclamationmark"
            case .message: return "envelope"
            }
        }
    }

    /// The marks the Mac puts around a project's name, U+201C and U+201D
    /// (`AlertSentenceTests` holds them to its source text).
    private static let nameMarks = (opening: "\u{201C}", closing: "\u{201D}")

    /// Whether the sentence holds `name` between those marks, byte for byte.
    /// This is all a sentence is ever asked about a project: no name is
    /// taken out of it.
    static func names(_ name: String, in body: String) -> Bool {
        body.utf8.contains((nameMarks.opening + name + nameMarks.closing).utf8)
    }

    /// The sentence with the spaces that may not end a line made unbreakable:
    /// a number stays with the word it counts, "min in" together, and a dash
    /// with the word before it, so no line begins with one. A clock time
    /// counts nothing.
    static func drawn(_ body: String) -> String {
        var line = ""
        var before: Substring?
        for word in body.split(separator: " ", omittingEmptySubsequences: false) {
            if let before {
                let counts: Bool = !before.isEmpty && before.allSatisfy { $0.isNumber } && word.first?.isLetter == true
                line += counts || word == "—" || (before == "min" && word == "in") ? "\u{00A0}" : " "
            }
            line += word
            before = word
        }
        return line
    }

    /// The unseen character a drawn line may break at: a zero-width space.
    static let breakPoint: Character = "\u{200B}"

    /// `text` with a `breakPoint` directly after each underscore that an
    /// ASCII letter or digit follows, so a long name breaks there as it does
    /// after a hyphen. Nothing else in it changes: without the break points
    /// it is `text` again. It is for drawing alone, in the view that draws
    /// it: VoiceOver, and whatever reads or files an alert, has the text as
    /// it came.
    static func breakable(_ text: String) -> String {
        var line = ""
        var afterUnderscore = false
        for scalar in text.unicodeScalars {
            let character = Character(scalar)
            if afterUnderscore && character.isASCII && (character.isLetter || character.isNumber) { line.append(breakPoint) }
            line.unicodeScalars.append(scalar)
            afterUnderscore = scalar == "_"
        }
        return line
    }
}

extension PhoneAlert {
    /// The row's glyph: what a session alert's sentence is about, and in the
    /// lid lane the lane's bell, whatever the words. The Mac sends its test
    /// message there, so it looks as a lid alert does.
    var symbol: String {
        switch lane {
        case .session: return AlertSentence.Subject(body).symbol
        case .lid: return lane.symbol
        }
    }
}
