import Foundation
import NapCatWire

/// What the main screen says of this phone's answer to one prompt (#437),
/// in the caption register. Of a prompt that waits it is what the prompt's
/// sheet says: the note, or else the state line once an answer is under way,
/// saved or there already. Of a prompt that has ended with its answer left
/// Unverified, Unsigned, Unsent or Unconfirmed it says how the prompt ended,
/// and what became of the answer, with the severity that answer's note has
/// while its prompt waits. An answer that may have reached the Mac is a
/// warning, and is never said to be unsent.
struct AnswerLine: Identifiable, Equatable, Sendable {
    let request: PendingRequest
    let line: PhoneLine
    /// Whether the prompt has ended (expired or withdrawn).
    let hasEnded: Bool

    var id: PromptID { request.id }

    /// The line for where a prompt stands and what became of the answer to
    /// it, on an iPhone whose pairing stands as `key` says; nil when there is
    /// nothing to say.
    static func line(phase: RequestPhase, answer: RequestAnswer, mayHaveLanded: ApprovalWire.Verdict?, at now: Date,
                     biometric: BiometryKind?, key: PhoneKeyring.Health) -> PhoneLine? {
        switch phase {
        case .pending:
            let status = RequestStatus(phase: phase, answer: answer, mayHaveLanded: mayHaveLanded)
            if case .pending = status { return status.note(key: key) }
            return status.line(at: now, biometric: biometric)
        case .expired: return ended("Expired", answer: answer, mayHaveLanded: mayHaveLanded)
        case .withdrawn: return ended("Withdrawn", answer: answer, mayHaveLanded: mayHaveLanded)
        }
    }

    /// A saved answer, and one that was there already, leave nothing to say.
    /// Then an answer that may have reached the Mac says so, whatever a later
    /// try came to, one under way included. Only then does one left
    /// Unverified, Unsigned or Unsent say that it was not sent: a warning
    /// where it was not confirmed, an error where this iPhone could not sign
    /// or save it.
    private static func ended(_ how: String, answer: RequestAnswer, mayHaveLanded: ApprovalWire.Verdict?) -> PhoneLine? {
        switch (answer, mayHaveLanded) {
        case (.sent, _), (.answeredElsewhere, _): return nil
        case (_, let verdict?), (.unconfirmed(let verdict), nil):
            return PhoneLine(text: "\(how) — \(RequestStatus.name(verdict)) may have reached your Mac", severity: .warning)
        case (.notConfirmed, nil): return notSent(how, severity: .warning)
        case (.unsigned, nil), (.unsent, nil): return notSent(how, severity: .error)
        case (.none, nil), (.confirming, nil), (.sending, nil): return nil
        }
    }

    private static func notSent(_ how: String, severity: PhoneSeverity) -> PhoneLine {
        PhoneLine(text: "\(how) — your answer was not sent", severity: severity)
    }
}

extension RequestInbox {
    /// What there is to say at `now` of the answer to each prompt held here,
    /// newest first. Read from the entries each time, and kept nowhere.
    func answerLines(at now: Date) -> [AnswerLine] {
        requests.compactMap { request in
            guard let entry = entries[request.id], let phase = phase(of: request.id, at: now),
                  let line = AnswerLine.line(phase: phase, answer: entry.answer, mayHaveLanded: entry.mayHaveLanded, at: now,
                                             biometric: biometry.kind, key: keyHealth) else { return nil }
            return AnswerLine(request: request, line: line, hasEnded: !phase.isPending)
        }
    }
}
