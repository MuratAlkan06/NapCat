import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// One table of severities for every screen (#442): what this iPhone knows of
/// a thing gives its class, and its class its severity, so the same thing never
/// reads "Warning" on one screen and "Error" on another. Every case of the
/// prompt's, the pairing's and the reply's screens and of Settings is named
/// with its class: a new case fails to compile here until it has one. The main
/// screen's lines of an answer are in `AnswerLineTests`' table, and its lines of
/// the pairing here, beside Settings' (#453).
@MainActor @Suite struct SeverityTableTests {
    /// What this iPhone knows.
    enum Class: CaseIterable {
        /// Under way, done, ready.
        case plain
        /// Ended elsewhere, by itself or by the owner's own Cancel; or a fact
        /// that asks for nothing.
        case over
        /// Blocked before an attempt, or an input the rule refuses; the last
        /// minute of a prompt or of a reply offer; notifications that are off.
        case blocked
        /// The match was not given: nothing was attempted.
        case notGiven
        /// It may have gone out.
        case mayBeOut
        /// An attempt that certainly put nothing out.
        case nothingOut
        /// It can't work from here, whatever went out.
        case cannotWork

        var severity: PhoneSeverity {
            switch self {
            case .plain: .nominal
            case .over: .info
            case .blocked, .notGiven, .mayBeOut: .warning
            case .nothingOut, .cannotWork: .error
            }
        }
    }

    typealias Row = (line: PhoneLine?, is: Class)

    static let now = OutcomeFeelTests.now

    // MARK: A prompt's screen

    static func state(_ status: RequestStatus) -> Class {
        switch status {
        case .pending(let until, _): RequestStatus.minutesLeft(until: until, now: now) >= 1 ? .plain : .blocked
        case .confirming, .sending, .sent: .plain
        case .answered, .expired, .withdrawn: .over
        }
    }

    static func note(_ note: RequestNote) -> Class {
        switch note {
        case .notConfirmed: .notGiven
        case .unsigned, .unsent: .nothingOut
        case .unconfirmed: .mayBeOut
        }
    }

    static func unpaired(_ reason: PhoneKeyring.UnpairedReason) -> Class {
        switch reason {
        case .neverPaired, .enrollmentChanged, .unreadable, .pairAgain: .blocked
        }
    }

    static func prompt() throws -> [Row] {
        let soon: RequestStatus = .pending(until: now.addingTimeInterval(30), note: nil)
        var rows: [Row] = (OutcomeFeelTests.statuses() + [soon]).map { ($0.line(at: now), state($0)) }
        let notes: [RequestNote] = [.notConfirmed, .unsigned, .unsent, .unconfirmed(.allow), .unconfirmed(.deny)]
        // AMENDED (#453, deliberate): each note for every state of the pairing,
        // so each of Unsigned's three sentences (was: one note for each).
        for health in SettingsScreenTests.healths { rows += notes.map { (RequestStatus.pending(until: now, note: $0).note(key: health), note($0)) } }
        for kind in BiometryKind.allCases.map(Optional.init) + [nil] {
            rows.append((PendingRequestScreen.answersUnavailable(kind), .blocked))
            for reason in [PhoneKeyring.UnpairedReason.neverPaired, .enrollmentChanged, .unreadable, .pairAgain] {
                rows.append((PendingRequestScreen.unpaired(reason, kind), unpaired(reason)))
            }
        }
        rows += BiometryKind.allCases.map { (PendingRequestScreen.enrollmentChanged($0), .blocked) }
        rows += [(PendingRequestScreen.longInput, .plain), (PendingRequestScreen.readOnlyLine, .over), (PendingRequestScreen.moreWaiting(2), .over)]
        return rows
    }

    // MARK: The pairing's screen

    static func failure(_ failure: PairingCeremony.Failure) -> Class {
        switch failure {
        case .noKey, .notSigned, .unsent: .nothingOut
        case .alreadyAnswered, .notKept: .cannotWork
        case .notConfirmed: .notGiven
        case .unconfirmed: .mayBeOut
        case .noCamera: .blocked
        }
    }

    static func phase(_ phase: PairingCeremony.Phase, _ camera: CameraState, _ biometry: BiometricAvailability) -> Class {
        switch phase {
        case .scanning:
            if case .unavailable = biometry { return .blocked }
            switch camera {
            case .ready, .notAsked: return .plain
            case .off, .unsupported: return .blocked
            }
        case .refused: return .blocked
        case .confirming, .saving, .waiting, .paired: return .plain
        case .cancelled, .expired: return .over
        case .failed(let why): return failure(why)
        }
    }

    static func pairing() -> [Row] {
        var rows: [Row] = []
        for biometry in BiometryKind.allCases.map(BiometricAvailability.available) + PairingScreenTests.everyUnavailable {
            for camera in CameraState.allCases {
                rows += PairingScreenTests.everyPhase.map { (PairingScreenTests.line($0, camera, biometry), phase($0, camera, biometry)) }
            }
        }
        for left: TimeInterval in [299, 60, 59, 0] { rows.append((PairingScreen.timeLeft(until: now.addingTimeInterval(left), now: now), .plain)) }
        return rows
    }

    // MARK: The reply's screen

    static func write(_ write: ReplyWrite) -> Class {
        switch write {
        case .none, .confirming, .sending, .sent: .plain
        case .notConfirmed: .notGiven
        case .unsigned, .unsent: .nothingOut
        case .mayHaveLanded: .mayBeOut
        }
    }

    static func status(_ word: ReplyStatusWord) -> Class {
        switch word {
        case .delivered: .plain
        case .sentNotConfirmed: .mayBeOut
        case .notDelivered, .refused: .cannotWork
        case .answeredAtMac, .expired, .withdrawn, .ended: .over
        }
    }

    static func verdict(_ verdict: ReplyComposer.Verdict) -> Class {
        switch verdict {
        case .ready, .empty: .plain
        case .tooLong, .refusedCharacter, .leadingSymbol, .notText: .blocked
        }
    }

    static func reply() -> [Row] {
        var rows: [Row] = ReplyWrite.allCases.map { (ReplyScreen.writeLine($0), write($0)) }
        rows += ReplyStatusWord.allCases.map { (ReplyScreen.statusLine($0), status($0)) }
        rows += ReplyComposer.Verdict.allCases.map { (ReplyScreen.verdictLine($0), verdict($0)) }
        rows += (BiometryKind.allCases.map(Optional.init) + [nil]).map { (ReplyScreen.unavailableLine($0), .blocked) }
        rows += [(ReplyScreen.emptyLine, .plain), (ReplyScreen.cutLine, .over), (ReplyScreen.suppressedLine, .over),
                 (ReplyScreen.frozenLine, .mayBeOut), (ReplyScreen.lastMinuteLine, .blocked), (ReplyScreen.promptsWaiting(1), .over),
                 // #452: the end of a card, by its time and of its draft.
                 (ReplyScreen.timeOverLine, .over), (ReplyScreen.draftUnsentLine, .blocked)]
        return rows
    }

    // MARK: Settings

    static func stop(_ phase: RemoteStop.Phase) -> Class {
        switch phase {
        case .idle, .stopping, .stopped: .plain
        case .failed: .nothingOut
        case .unconfirmed: .mayBeOut
        }
    }

    static func health(_ health: PhoneKeyring.Health) -> Class {
        switch health {
        case .paired: .plain
        case .enrollmentChanged: .blocked
        case .unpaired(.neverPaired): .over
        case .unpaired(.enrollmentChanged), .unpaired(.unreadable), .unpaired(.pairAgain): .blocked
        }
    }

    static func notifications(_ permission: NotificationPermission) -> Class {
        switch permission {
        case .checking, .on: .plain
        case .off: .blocked
        }
    }

    static func settings() -> [Row] {
        let phases: [RemoteStop.Phase] = [.idle, .stopping, .stopped, .failed, .unconfirmed]
        let permissions: [NotificationPermission] = [.checking, .on, .off]
        var rows: [Row] = phases.map { (SettingsScreen.stopLine($0), stop($0)) }
        rows += SettingsScreenTests.healths.map { (SettingsScreen.pairingStatus($0, .faceID), health($0)) }
        rows += permissions.map { ($0.line, notifications($0)) }
        return rows
    }

    // MARK: The main screen

    /// What it says of the pairing (#453): Settings' own classes.
    static func mainScreen() -> [Row] {
        AnswerLineTests.kinds.flatMap { kind in SettingsScreenTests.healths.map { (PairingLine.line(for: $0, kind), health($0)) } }
    }

    // MARK: The table

    /// Each line has its class's severity, on every screen; each class is met;
    /// and what says that nothing went out, or that something can't work from
    /// here, begins with "Error" for VoiceOver.
    @Test func eachLineHasItsClassesSeverity() throws {
        let screens: [(name: String, rows: [Row])] = [("a prompt", try Self.prompt()), ("a pairing", Self.pairing()), ("a reply", Self.reply()),
                                                      ("Settings", Self.settings()), ("the main screen", Self.mainScreen())]
        var met: Set<Class> = []
        for (name, rows) in screens {
            for (line, is_) in rows {
                guard let line else { continue }
                #expect(line.severity == is_.severity, "\(name): \(line.text) is \(is_)")
                #expect(line.spoken.hasPrefix("Error: ") == [.nothingOut, .cannotWork].contains(is_), "\(name): \(line.spoken)")
                met.insert(is_)
            }
            #expect(rows.count > 5, "\(name)")
        }
        #expect(met == Set(Class.allCases))
    }

    /// The same words are never of two severities, but for the one sentence on
    /// an ended prompt whose answer was not sent, on the main screen alone
    /// (`AnswerLineTests.anEndedPromptsLineHasItsNotesSeverity`).
    @Test func theSameWordsHaveOneSeverity() throws {
        let lines: [PhoneLine] = (try Self.prompt() + Self.pairing() + Self.reply() + Self.settings() + Self.mainScreen()).compactMap(\.line)
        let severities: [String: Set<PhoneSeverity>] = Dictionary(grouping: lines, by: \.text).mapValues { Set($0.map(\.severity)) }
        #expect(severities.count > 60, "\(severities.count)")
        for (text, found) in severities { #expect(found.count == 1, "\(text): \(found)") }
    }
}
