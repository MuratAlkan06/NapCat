import NapCatWire

/// The sheet over the main screen (#422): nothing (nil), Settings, the
/// pairing screen of a launch, one prompt, or the replies. One value, so one
/// sheet at a time, and one pure function (`next`) gives the value after each
/// event: every way in and every close goes through it.
///
/// A push the owner taps changes the value only from nothing. Nothing is kept
/// for later: a close gives nothing, whatever came while the sheet was up.
/// As the app enters the background a prompt gives nothing too, and every
/// other value stays (#435).
enum RootSheet: Hashable, Identifiable, Sendable {
    case settings
    case pairing
    case prompt(PromptID)
    case replies

    var id: Self { self }

    enum Event: Equatable, Sendable {
        /// The app was launched, to open on this, or on the main screen.
        case launched(RootSheet?)
        /// The owner chose it on the main screen: the gear, a waiting prompt
        /// or the replies' card.
        case chosen(RootSheet)
        /// The owner tapped a push whose sheet can open at once: an offer's.
        case tapped(RootSheet)
        /// The prompt whose push the owner tapped is here: it was, or it has
        /// been read since.
        case read(PromptID)
        /// The sheet that was up is closed.
        case closed
        /// The app entered the background.
        case left
    }

    static func next(_ shown: RootSheet?, after event: Event) -> RootSheet? {
        switch event {
        case .launched(let first): first
        case .chosen(let chosen): chosen
        case .tapped(let asked): shown ?? asked
        case .read(let prompt): shown ?? .prompt(prompt)
        case .closed: nil
        case .left: if case .prompt = shown { nil } else { shown }
        }
    }

    /// What a launch opens on: Settings when it is asked for, then the
    /// pairing screen, then the prompt the launch came with.
    static func atLaunch(opensSettings: Bool, pairs: Bool, prompt: PromptID?) -> RootSheet? {
        if opensSettings { return .settings }
        if pairs { return .pairing }
        return prompt.map(RootSheet.prompt)
    }

    /// Whether the prompts are read once as it closes: a pairing made in
    /// Settings or on the pairing screen can make a stored on take effect.
    var readsPromptsAsItCloses: Bool {
        switch self {
        case .settings, .pairing: true
        case .prompt, .replies: false
        }
    }

    /// Whether the reply board is read as it closes: a pairing made or
    /// replaced in Settings.
    var readsRepliesAsItCloses: Bool {
        switch self {
        case .settings: true
        case .pairing, .prompt, .replies: false
        }
    }
}
