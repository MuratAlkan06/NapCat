// F4 replies: the Mac's Replies switch, as pure state. Design:
// design/remote-approvals.md, "The Replies switch". I/O-free — no socket, no
// file, no defaults, no clock, no logging: the controller
// (RepliesController) feeds it events and performs the effects it returns,
// so every rule here is a table row in RepliesPolicyTests.
//
// Off by default. Only the owner's switch-on at this Mac, read back as
// stored, turns Replies on, and then only while this build reaches iCloud,
// the slot reads paired and no remote stop is in force; otherwise they read
// off or unavailable, with one closed reason, and nothing listens. The
// stopped fact is handed in with every event and judged first.
//
// Every way Replies end hands the host its own cause (`ReplyKillCause`)
// through one effect, `.end`, which comes before any other effect of its
// event. No event that ends them asks for a reading of the pairing.
//
// The line that says the host turned Replies off is kept as one closed code
// (`RepliesNote`), so it is there again when NapCat has quit and opened: a
// run that finds the code starts as the host's own off left the last one,
// off and kept off, with that line. The code never turns Replies on.
//
// While Replies are on, one line says why offers do not get through
// (`RepliesTrouble`), in memory alone. What the offers' side tells of an
// offer (`RepliesOfferReport`) has no effect in any state: it starts nothing,
// ends nothing and writes nothing. Whatever leaves Replies not on takes the
// line with it.

/// Why Replies are switched on and nothing listens. The first that holds.
enum RepliesHold: Equatable, CaseIterable, Sendable {
    /// This build cannot reach iCloud.
    case noICloud
    /// The reading of the paired iPhone is out.
    case checking
    /// No iPhone is paired, or its pairing could not be read as live.
    case notPaired
    /// The reply link's socket could not be opened.
    case notListening
}

/// Where Replies stand.
enum RepliesPhase: Equatable, Sendable {
    /// Switched off — the default. No socket, no link, no timer and no armed
    /// file.
    case off
    /// Switched on, and nothing listens.
    case unavailable(RepliesHold)
    /// Switched on, and the host answered that it listens.
    case on
}

/// What the owner is told after the host turned Replies off by itself: one
/// of three, each shown as one fixed line until the owner turns Replies on
/// again. Its raw value is the code the line is kept as in NapCat's own
/// preferences: a stored format, so no spelling is ever changed or reused.
enum RepliesNote: String, Equatable, CaseIterable, Sendable {
    /// A session reported a reply it could not confirm.
    case unconfirmed = "unconfirmed"
    /// A session sent no word after a reply.
    case noWord = "noWord"
    /// A session reported a reply as a command.
    case command = "command"

    /// One case each for the host's five values, and no default.
    init(_ halt: ReplyLinkHost.Halt) {
        self = switch halt {
        case .kept, .late, .mismatch: .unconfirmed
        case .noWord: .noWord
        case .command: .command
        }
    }
}

/// What the offers' side tells the policy of one offer: a result, and
/// nothing else.
enum RepliesOfferReport: Equatable, CaseIterable, Sendable {
    /// Saved, its slot still open and no stop meanwhile.
    case published
    /// Its save failed.
    case notSaved
    /// iCloud did not answer: the stop was not read before it, or its save
    /// was not confirmed.
    case unanswered
    /// This Mac did not sign it, or did not sign a status: its key was not
    /// restored, was not the stored one, or gave no signature.
    case notSigned
}

/// Why offers do not get through while Replies are on: each shown as one
/// fixed line until the next published offer, or until Replies are not on.
enum RepliesTrouble: Equatable, CaseIterable, Sendable {
    /// An offer's save failed, or iCloud twice did not answer.
    case iCloud
    /// The armed file could not be made, so no session looks for the link.
    case sessions
    /// This Mac's key did not sign.
    case key
}

/// The Replies switch as stored, read twice: what the app's OWN persistent
/// domain holds (`own`) and what the defaults search list reads
/// (`searched`).
struct StoredReplies {
    let own: Any?
    let searched: Any?

    /// On only when both are a Bool `true`, as the approvals switch is read
    /// (`RemoteApprovalsPolicy.enabled`): anything else reads off, and a
    /// value outside the app's own domain never turns it on.
    var readsOn: Bool { RemoteApprovalsPolicy.enabled(stored: own, searched: searched) }
    /// Off as written: neither is a Bool `true`.
    var readsOff: Bool { (own as? Bool) != true && (searched as? Bool) != true }
}

/// The kept line as stored: what the app's OWN persistent domain holds under
/// its key (`own`), never what the search list reads.
struct StoredRepliesNote {
    let own: Any?

    /// The line the stored value names: a text that is one of the three
    /// codes, exactly. Anything else names none.
    var note: RepliesNote? { (own as? String).flatMap { RepliesNote(rawValue: $0) } }
    /// Nothing is stored.
    var isGone: Bool { own == nil }
}

/// What one transition asks the controller to do, in order.
enum RepliesEffect: Equatable, Sendable {
    /// End every open reply: the host's stop with this cause, then the armed
    /// file's removal.
    case end(ReplyKillCause)
    /// Keep the line the host's own off left, as its code, and read it back.
    case storeNote(RepliesNote)
    /// Remove the kept line's code, and read it back as gone.
    case clearNote
    /// Write the stored switch off, and read it back.
    case storeOff
    /// Read whether an iPhone is paired, off the main actor; reported back
    /// as `.slotRead(_:)`.
    case readSlot
    /// Start the host; reported back as `.started(_:)`.
    case start
    /// Make the armed file: the host answered that it listens.
    case makeArmedFile
    /// Ask for the owner's re-arm, which clears a remote stop.
    case askRearm
    /// Drop a re-arm that is out: it turns nothing on.
    case dropRearm
}

/// What can happen to Replies.
enum RepliesEvent: Equatable, Sendable {
    /// A line a past run kept, found at launch: before the stored switch is
    /// first applied, and in a run in which nothing has happened yet.
    case noteKept(RepliesNote)
    /// The stored switch as read: at launch, whenever the menu or Settings
    /// opens, and once after a pairing was committed. A kept off stays off.
    case stored(Bool)
    /// The owner turned Replies on at this Mac, with the store's read-back
    /// of that write.
    case switchedOn(Bool)
    /// The owner turned Replies on at this Mac with a remote stop in force:
    /// nothing was written. The one event that asks for the re-arm.
    case switchedOnUnderStop
    /// The owner turned Replies off.
    case switchedOff
    /// The outcome of a `.readSlot`: whether an iPhone is paired.
    case slotRead(Bool)
    /// The outcome of a `.start`.
    case started(Bool)
    /// The owner's Unpair, or its Try Again.
    case unpaired
    /// A pairing is about to be committed.
    case pairingReplaced
    /// The host turned Replies off by itself, and told why.
    case halted(ReplyLinkHost.Halt)
    /// What became of an offer. It has no effect, in any state.
    case offered(RepliesOfferReport)
    /// The armed file could not be made after the host's start. It has no
    /// effect, in any state.
    case armedFileNotMade
    /// A remote stop was found: the stored switch is off already.
    case remoteStop
    /// NapCat is quitting: final.
    case shutdown
}

/// The Replies switch's state machine.
struct RepliesState: Equatable, Sendable {
    /// Whatever leaves it not `.on` takes `trouble` with it, and what counts
    /// toward it.
    private(set) var phase: RepliesPhase = .off {
        didSet { if phase != .on { forgetOffers() } }
    }
    /// An off is kept: no read of the stored switch turns Replies on. Only
    /// an owner's switch-on the store confirms releases it.
    private(set) var offKept = false
    /// What the host's own off left for the owner to read, in this run or in
    /// a past one. Only an owner's switch-on the store confirms clears it.
    private(set) var note: RepliesNote?
    /// Why offers do not get through while Replies are on, the newest reason;
    /// nil while none is known. In memory alone.
    private(set) var trouble: RepliesTrouble?
    /// Whether iCloud did not answer for an offer since the last one
    /// published: the next time shows.
    private(set) var unanswered = false
    /// After `.shutdown` nothing starts again.
    private(set) var shutDown = false

    var enabled: Bool { phase != .off }

    /// `stopped`: whether a remote stop is in force as the event runs.
    /// `reachable`: whether this build reaches iCloud.
    mutating func apply(_ event: RepliesEvent, stopped: Bool, reachable: Bool) -> [RepliesEffect] {
        switch event {
        case .halted(let halt):
            // From any state, a quit's included. The line is kept before the
            // off is stored.
            let told = RepliesNote(halt)
            note = told
            return [keepOff(.repliesOff), .storeNote(told), .storeOff]
        case _ where shutDown:
            return []
        case .noteKept(let kept):
            // As the host's own off left the run that kept it. Nothing is
            // written, and nothing that has happened in this run is undone.
            guard !enabled, !offKept else { return [] }
            offKept = true
            note = kept
            return []
        case .shutdown:
            shutDown = true
            phase = .off
            return [.end(.quit)]
        case .switchedOff:
            return [keepOff(.repliesOff), .storeOff, .dropRearm]
        case .unpaired:
            return [keepOff(.unpaired), .storeOff]
        case .remoteStop:
            return [keepOff(.remoteStop)]
        case .pairingReplaced:
            if enabled { phase = .unavailable(.checking) }
            return [.end(.pairingReplaced)]
        case .switchedOnUnderStop:
            return stopped ? underStop() + [.askRearm] : []
        case .stored where stopped, .switchedOn where stopped, .slotRead where stopped, .started where stopped:
            return underStop()
        case .stored(true):
            return offKept ? [] : turnOn(reachable: reachable)
        case .switchedOn(true):
            offKept = false
            note = nil
            // The kept line goes before the pairing is read; an end, where
            // there is one, stays first.
            let effects = turnOn(reachable: reachable)
            return reachable ? [.clearNote] + effects : effects + [.clearNote]
        case .stored(false), .switchedOn(false):
            guard enabled else { return [] }
            phase = .off
            return [.end(.repliesOff)]
        case .slotRead(let paired):
            return slotRead(paired, reachable: reachable)
        case .started(let listening):
            guard enabled else { return [] }
            phase = listening ? .on : .unavailable(.notListening)
            return listening ? [.makeArmedFile] : []
        case .offered(let report):
            // Told of an offer, never of the pairing: whatever it says, it
            // has no effect.
            take(report, stopped: stopped)
            return []
        case .armedFileNotMade:
            // Replies stay on. The start after the next off makes it again.
            if counts(stopped) { trouble = .sessions }
            return []
        }
    }

    /// Whether what is told of the offers counts: while Replies are on with no
    /// stop in force. Otherwise no line stands.
    private mutating func counts(_ stopped: Bool) -> Bool {
        if phase == .on, !stopped { return true }
        forgetOffers()
        return false
    }

    /// What one offer came to, as the line shows it. A failed save and a
    /// refusal of the key show at the first; an answer that did not come from
    /// iCloud at the second with no published offer in between. The newest
    /// reason shows.
    private mutating func take(_ report: RepliesOfferReport, stopped: Bool) {
        guard counts(stopped) else { return }
        switch report {
        case .published: forgetOffers()
        case .notSaved: trouble = .iCloud
        case .unanswered:
            if unanswered { trouble = .iCloud }
            unanswered = true
        case .notSigned: trouble = .key
        }
    }

    private mutating func forgetOffers() {
        trouble = nil
        unanswered = false
    }

    /// Off, and kept off.
    private mutating func keepOff(_ cause: ReplyKillCause) -> RepliesEffect {
        phase = .off
        offKept = true
        return .end(cause)
    }

    /// An event judged with a remote stop in force turns nothing on, keeps
    /// the off, and ends what is on.
    private mutating func underStop() -> [RepliesEffect] {
        let wasEnabled = enabled
        let end = keepOff(.remoteStop)
        return wasEnabled ? [end] : []
    }

    /// Switched on: the pairing is read first, every time. A reason already
    /// shown stands until the reading returns, and so does `.on`.
    private mutating func turnOn(reachable: Bool) -> [RepliesEffect] {
        guard reachable else {
            let ends: [RepliesEffect] = phase == .on ? [.end(.repliesOff)] : []
            phase = .unavailable(.noICloud)
            return ends
        }
        if phase == .off || phase == .unavailable(.noICloud) { phase = .unavailable(.checking) }
        return [.readSlot]
    }

    /// Not paired ends what is on; the stored switch stays. Paired starts
    /// the host unless it listens already.
    private mutating func slotRead(_ paired: Bool, reachable: Bool) -> [RepliesEffect] {
        guard enabled else { return [] }
        guard paired else {
            let ends: [RepliesEffect] = phase == .on ? [.end(.pairingNotLive)] : []
            phase = .unavailable(.notPaired)
            return ends
        }
        return phase == .on || !reachable ? [] : [.start]
    }
}
