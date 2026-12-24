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
