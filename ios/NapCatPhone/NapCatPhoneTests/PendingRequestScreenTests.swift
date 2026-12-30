import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing
import UIKit

/// The request screen's words, offers, redraw schedule and wiring (F4,
/// slice S3). SwiftUI composition cannot be driven headlessly, so the
/// composition is locked over the source, and each lock is run against
/// mutated copies so it can fail.
@MainActor
@Suite struct PendingRequestScreenTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static let everyStatus: [RequestStatus] = [
        .pending(until: now.addingTimeInterval(540), note: nil),
        .pending(until: now.addingTimeInterval(540), note: .notConfirmed),
        .pending(until: now.addingTimeInterval(540), note: .unsent),
        .pending(until: now.addingTimeInterval(540), note: .unconfirmed(.allow)),
        .pending(until: now.addingTimeInterval(540), note: .unconfirmed(.deny)),
        .pending(until: now.addingTimeInterval(540), note: .unsigned),
        .confirming(.allow), .confirming(.deny), .sending(.allow), .sending(.deny), .sent(.allow), .sent(.deny), .answered, .expired,
        .withdrawn,
    ]

    /// A resend under way after iCloud left an answer unconfirmed (#154):
    /// each reads as its twin in `everyStatus` but for the footnote.
    static let everyResend: [RequestStatus] = [
        .confirming(.allow, afterUnconfirmed: true), .confirming(.deny, afterUnconfirmed: true),
        .sending(.allow, afterUnconfirmed: true), .sending(.deny, afterUnconfirmed: true),
    ]

    /// Every note again, on a request with another end.
    static let everyNoteToAnotherEnd: [RequestStatus] = everyStatus.compactMap { status in
        guard case .pending(let until, let note?) = status else { return nil }
        return .pending(until: until.addingTimeInterval(-60), note: note)
    }

    /// Every note, for each state of the pairing (#453).
    static let everyNote: [PhoneLine] = everyStatus.flatMap { status in SettingsScreenTests.healths.compactMap { status.note(key: $0) } }

    // MARK: The words

    /// Every line the screen can show is in the caption register: one state
    /// word, an em dash, the cause, no closing period.
    static let everyUnavailableLine = (BiometryKind.allCases.map { Optional($0) } + [nil])
        .map(PendingRequestScreen.answersUnavailable)
    /// Every pairing line: unpaired for each reason, and changed.
    static let everyPairingLine = [PhoneKeyring.UnpairedReason.neverPaired, .enrollmentChanged, .unreadable, .pairAgain]
        .flatMap { reason in (BiometryKind.allCases.map { Optional($0) } + [nil]).map { PendingRequestScreen.unpaired(reason, $0) } }
        + BiometryKind.allCases.map(PendingRequestScreen.enrollmentChanged)

    @Test func everyLineIsInTheCaptionRegister() {
        var lines = Self.everyStatus.map { $0.line(at: Self.now) } + Self.everyNote
        lines += Self.everyUnavailableLine + Self.everyPairingLine
        lines += Self.everyStatus.flatMap { status in BiometryKind.allCases.map { status.line(at: Self.now, biometric: $0) } }
        lines.append(RequestStatus.pending(until: Self.now.addingTimeInterval(30), note: nil).line(at: Self.now))
        lines.append(PendingRequestScreen.longInput)
        lines.append(PendingRequestScreen.readOnlyLine)
        for line in lines {
            #expect(ListStateTests.captionRegisterFailures(line.text).isEmpty,
                    "\(ListStateTests.captionRegisterFailures(line.text))")
        }
    }

    @Test func theLinesSayExactlyThis() {
        func text(_ status: RequestStatus) -> String { status.line(at: Self.now).text }
        #expect(text(.pending(until: Self.now.addingTimeInterval(540), note: nil)) == "Pending — expires in 9 min")
        #expect(RequestStatus.confirming(.allow).line(at: Self.now, biometric: .faceID).text
                == "Confirming — Allow, waiting for Face ID")
        #expect(RequestStatus.confirming(.deny).line(at: Self.now, biometric: .faceID).text
                == "Confirming — Deny, waiting for Face ID")
        #expect(RequestStatus.confirming(.deny).line(at: Self.now, biometric: .touchID).text
                == "Confirming — Deny, waiting for Touch ID")
        #expect(text(.confirming(.allow)) == "Confirming — Allow, waiting for the biometric match")
        #expect(text(.sending(.allow)) == "Sending — saving Allow to iCloud")
        #expect(text(.sent(.allow)) == "Sent — Allow is saved; your Mac hasn't confirmed it")
        #expect(text(.sent(.deny)) == "Sent — Deny is saved; your Mac hasn't confirmed it")
        #expect(text(.answered) == "Answered — an answer to this prompt was already saved")
        #expect(text(.expired) == "Expired — only your Mac can answer it now")
        #expect(text(.withdrawn) == "Withdrawn — this prompt was taken back")
        #expect(PendingRequestScreen.allowTitle(.faceID) == "Allow with Face ID")
        #expect(PendingRequestScreen.allowTitle(.touchID) == "Allow with Touch ID")
        #expect(PendingRequestScreen.denyTitle(.faceID) == "Deny with Face ID")
        #expect(PendingRequestScreen.denyTitle(.opticID) == "Deny with Optic ID")
        #expect(PendingRequestScreen.answerHint(.faceID) == "Asks for Face ID first.")
        // #442: each answer's own glyph, the pairing sheet's own pair.
        #expect(ApprovalWire.Verdict.allCases.map(PendingRequestScreen.symbol) == ["checkmark", "xmark"])
        #expect([PairingScreen.matchSymbol, PairingScreen.cancelSymbol] == ["checkmark", "xmark"])
        #expect(PendingRequestScreen.againTitle(.allow, .faceID) == "Send Allow again with Face ID")
        #expect(PendingRequestScreen.againTitle(.deny, .touchID) == "Send Deny again with Touch ID")
        // AMENDED (#442, deliberate): words true for every cause, a lockout
        // too, and "this iPhone" (was: "needs Face ID turned on"; "this phone").
        #expect(PendingRequestScreen.answersUnavailable(.faceID).text
                == "Unavailable — answering needs Face ID; answer on your Mac")
        #expect(PendingRequestScreen.answersUnavailable(nil).text
                == "Unavailable — this iPhone can't confirm answers with biometrics; answer on your Mac")
        #expect(RequestStatus.pending(until: Self.now, note: .notConfirmed).note(key: .paired)?.text
                == "Unverified — your answer wasn't confirmed, so nothing was sent")
        // AMENDED (#453, deliberate): what to do next follows where the pairing
        // stands (was: "try again" for every state).
        let unsigned: RequestStatus = .pending(until: Self.now, note: .unsigned)
        for key in [PhoneKeyring.Health.paired, .enrollmentChanged] {
            #expect(unsigned.note(key: key)?.text == "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; try again")
        }
        for reason in [PhoneKeyring.UnpairedReason.neverPaired, .enrollmentChanged, .pairAgain] {
            #expect(unsigned.note(key: .unpaired(reason))?.text
                    == "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; pair again with your Mac")
        }
        #expect(unsigned.note(key: .unpaired(.unreadable))?.text
                == "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; answer on your Mac")
        #expect(RequestStatus.pending(until: Self.now, note: .unconfirmed(.allow)).note(key: .paired)?.text
                == "Unconfirmed — Allow may already have reached your Mac; only Allow can be sent again")
        #expect(RequestStatus.pending(until: Self.now, note: .unconfirmed(.deny)).note(key: .paired)?.text
                == "Unconfirmed — Deny may already have reached your Mac; only Deny can be sent again")
        // AMENDED (#442, deliberate): what to do with this prompt, then how to
        // answer here (was: the same two facts the other way round).
        #expect(PendingRequestScreen.unpaired(.neverPaired, .faceID).text
                == "Unpaired — answer this prompt on your Mac; pair this iPhone with your Mac to answer here")
        #expect(PendingRequestScreen.unpaired(.enrollmentChanged, .faceID).text
                == "Unpaired — Face ID changed, so this iPhone's key stopped working; pair again with your Mac")
        #expect(PendingRequestScreen.unpaired(.enrollmentChanged, nil).text
                == "Unpaired — your biometrics changed, so this iPhone's key stopped working; pair again with your Mac")
        #expect(PendingRequestScreen.unpaired(.unreadable, .faceID).text
                == "Unpaired — this iPhone couldn't read its key; answer on your Mac")
        #expect(PendingRequestScreen.unpaired(.pairAgain, .faceID).text
                == "Unpaired — this iPhone's pairing can't be used anymore; pair again with your Mac")
        #expect(PendingRequestScreen.enrollmentChanged(.faceID).text
                == "Changed — Face ID changed since pairing; if answering fails, pair again with your Mac")
        #expect(PendingRequestScreen.longInput.text == "Long — the input scrolls inside its box")
        #expect(PendingRequestScreen.readOnlyLine
                == PhoneLine(text: "Preview — answering from iPhone isn't on yet; answer on your Mac", severity: .info))
    }

    /// #194 design review: the read-only line is in the caption register,
    /// with no exception: one state word, an em dash, the cause, no closing
    /// period. AMENDED (#194 polish): its state is "Preview"; the review's
    /// two words, "Read only", were the register's one deviation until then.
    @Test func theReadOnlyLineIsInTheCaptionRegister() {
        let line: PhoneLine = PendingRequestScreen.readOnlyLine
        let failures: [String] = ListStateTests.captionRegisterFailures(line.text)
        #expect(failures.isEmpty, "\(failures)")
        #expect(line.severity == .info)
        #expect(line.spoken == "Note: Preview — answering from iPhone isn't on yet; answer on your Mac")
        for word in ["match", "sign", "signed", "confirm", "confirmed", "sent", "send"] {
            #expect(!line.text.split(whereSeparator: { !$0.isLetter }).contains { $0.lowercased() == word }, "'\(word)'")
        }
        // Not vacuous: the old two-word state fails the register.
        let old: String = "Read only — answering from iPhone isn't on yet; answer on your Mac"
        #expect(ListStateTests.captionRegisterFailures(old) == ["the state is not one word: Read only"])
    }

    /// The unavailable line names the biometric this phone has, and no
    /// other: never "Face ID or Touch ID".
    @Test(arguments: BiometryKind.allCases)
    func theUnavailableLineNamesThePhonesBiometric(_ kind: BiometryKind) {
        let text = PendingRequestScreen.answersUnavailable(kind).text
        #expect(text.contains(kind.name))
        for other in BiometryKind.allCases where other != kind {
            #expect(!text.contains(other.name), "'\(text)' names \(other.name)")
        }
        let unnamed = PendingRequestScreen.answersUnavailable(nil).text
        #expect(!unnamed.contains(kind.name), "'\(unnamed)' names \(kind.name) on a phone without it")
    }

    /// While the biometric prompt is up, the line says which answer the
    /// match will sign, and the biometric it waits for: Allow and Deny never
    /// read alike, and only this phone's biometric is named. The wait is
    /// nominal (nothing is wrong yet), and like every state word it claims
    /// nothing of the Mac.
    @Test(arguments: BiometryKind.allCases)
    func theConfirmingLineNamesTheAnswerBeingSigned(_ kind: BiometryKind) {
        let allow = RequestStatus.confirming(.allow).line(at: Self.now, biometric: kind)
        let deny = RequestStatus.confirming(.deny).line(at: Self.now, biometric: kind)
        #expect(allow.text != deny.text)
        for (line, named, other) in [(allow, "Allow", "Deny"), (deny, "Deny", "Allow")] {
            #expect(line.text.hasPrefix("Confirming — \(named), "), "\(line.text)")
            #expect(!line.text.contains(other), "\(line.text)")
            #expect(line.text.hasSuffix("waiting for \(kind.name)"), "\(line.text)")
            for elsewhere in BiometryKind.allCases where elsewhere != kind {
                #expect(!line.text.contains(elsewhere.name), "'\(line.text)' names \(elsewhere.name)")
            }
            #expect(line.severity == .nominal)
            #expect(line.spoken == line.text, "VoiceOver reads the line as it is")
        }
        // The biometric changes only the confirming line.
        for status in Self.everyStatus {
            if case .confirming = status { continue }
            #expect(status.line(at: Self.now, biometric: kind) == status.line(at: Self.now), "\(status)")
        }
    }

    /// Never "Allowed" or "Approved": a saved answer is sent, and only the
    /// Mac can say what it did with it.
    @Test func noLineClaimsTheMacActed() {
        let lines = Self.everyStatus.map { $0.line(at: Self.now).text } + Self.everyNote.map(\.text)
        for line in lines {
            for claim in ["Allowed", "Approved", "Denied", "Resolved", "Done"] {
                #expect(!line.contains(claim), "'\(line)' claims the Mac acted")
            }
        }
    }

    /// Every state reads differently in words alone.
    @Test func everyStateReadsDifferentlyWithoutColor() {
        let words = Self.everyStatus.map { [$0.note(key: .paired)?.text ?? "", $0.line(at: Self.now).text].joined(separator: "|") }
        #expect(Set(words).count == Self.everyStatus.count)
    }

    /// Whole minutes, rounded down; under a minute is said as such.
    @Test(arguments: [(600.0, "expires in 10 min"), (599, "expires in 9 min"), (61, "expires in 1 min"),
                      (60, "expires in 1 min"), (59, "expires in under a minute"), (1, "expires in under a minute")])
    func theExpiryLineNeverOverstates(_ seconds: TimeInterval, _ words: String) {
        #expect(RequestStatus.expiry(until: Self.now.addingTimeInterval(seconds), now: Self.now) == words)
    }

    /// Warnings carry a glyph and are spoken as such; quiet states are not.
    /// AMENDED (#442, deliberate): an answer this iPhone could not sign or
    /// save is an error (was: a warning).
    @Test func severitiesMatchWhatHappened() {
        #expect(RequestStatus.pending(until: Self.now, note: .unsigned).note(key: .paired)?.severity == .error)
        #expect(RequestStatus.pending(until: Self.now, note: .unsent).note(key: .paired)?.severity == .error)
        #expect(RequestStatus.pending(until: Self.now, note: .notConfirmed).note(key: .paired)?.severity == .warning)
        #expect(RequestStatus.pending(until: Self.now, note: .unconfirmed(.allow)).note(key: .paired)?.severity == .warning)
        #expect(RequestStatus.expired.line(at: Self.now).severity == .info)
        #expect(RequestStatus.withdrawn.line(at: Self.now).severity == .info)
        #expect(RequestStatus.sent(.allow).line(at: Self.now).severity == .nominal)
        #expect(Self.everyUnavailableLine.allSatisfy { $0.severity == .warning })
    }

    /// The last minute reads as a warning (the theme's warning glyph and
    /// tint, and "Warning:" for VoiceOver), so "under a minute" never looks
    /// like "8 min". The line changes only at the minute marks the sheet
    /// already redraws at: nothing counts down.
    @Test(arguments: [(600.0, PhoneSeverity.nominal), (61, .nominal), (60, .nominal), (59, .warning), (1, .warning)])
    func theLastMinuteIsAWarning(_ seconds: TimeInterval, _ severity: PhoneSeverity) {
        let until = Self.now.addingTimeInterval(seconds)
        let line = RequestStatus.pending(until: until, note: nil).line(at: Self.now)
        #expect(line.severity == severity)
        if severity == .warning {
            #expect(line.spoken == "Warning: Pending — expires in under a minute")
            #expect(PendingRequestSheet.schedule(now: until.addingTimeInterval(-90), until: until).contains(until.addingTimeInterval(-60)),
                    "the sheet redraws when the last minute starts")
        }
        // The same reading with a note keeps its warning.
        #expect(RequestStatus.pending(until: until, note: .unsent).line(at: Self.now).severity == severity)
    }

    // MARK: The offer

    /// Only an answerable request offers anything; then its answers where
    /// a biometric match is possible (each asks for one: the owner's
    /// uniform-signing ruling): both, or after an unconfirmed answer that
    /// one alone (#154); and neither where it is not, with the reason said
    /// instead. Deny is never on offer without the match.
    @Test func answersAreOfferedOnlyWhileAnswerable() {
        for status in Self.everyStatus {
            let offer = PendingRequestScreen.offer(for: status, biometry: .available(.faceID), key: .paired)
            if status.isAnswerable {
                #expect(offer == PendingRequestScreen.Offer(answers: .faceID, again: status.resend, caption: nil), "\(status)")
                let offered: [ApprovalWire.Verdict] = ApprovalWire.Verdict.allCases.filter(offer.offers)
                #expect(offered == status.answers, "\(status)")
                for unavailable in [BiometricAvailability.unavailable(.faceID), .unavailable(nil)] {
                    #expect(PendingRequestScreen.offer(for: status, biometry: unavailable, key: .paired)
                            == PendingRequestScreen.Offer(answers: nil,
                                                          caption: PendingRequestScreen.answersUnavailable(unavailable.kind)),
                            "\(status)")
                }
            } else {
                #expect(offer == .none, "\(status)")
                #expect(PendingRequestScreen.offer(for: status, biometry: .unavailable(.faceID), key: .paired) == .none, "\(status)")
                #expect(PendingRequestScreen.offer(for: status, biometry: .available(.faceID), key: .unpaired(.neverPaired)) == .none)
            }
        }
        #expect(!RequestStatus.expired.isAnswerable && !RequestStatus.withdrawn.isAnswerable)
    }

    /// Every answer is signed by the paired key, so an unpaired phone
    /// offers none (and says why, whatever its biometrics); a changed
    /// enrollment keeps both answers (the key decides) and says so.
    @Test func thePairingDecidesTheOffer() {
        let pending = RequestStatus.pending(until: Self.now.addingTimeInterval(540), note: nil)
        for reason in [PhoneKeyring.UnpairedReason.neverPaired, .enrollmentChanged, .unreadable, .pairAgain] {
            for biometry in [BiometricAvailability.available(.faceID), .unavailable(.touchID), .unavailable(nil)] {
                #expect(PendingRequestScreen.offer(for: pending, biometry: biometry, key: .unpaired(reason))
                        == PendingRequestScreen.Offer(answers: nil, caption: PendingRequestScreen.unpaired(reason, biometry.kind)))
            }
        }
        #expect(PendingRequestScreen.offer(for: pending, biometry: .available(.opticID), key: .enrollmentChanged)
                == PendingRequestScreen.Offer(answers: .opticID, caption: PendingRequestScreen.enrollmentChanged(.opticID)))
        #expect(PendingRequestScreen.offer(for: pending, biometry: .unavailable(.faceID), key: .enrollmentChanged)
                == PendingRequestScreen.Offer(answers: nil, caption: PendingRequestScreen.answersUnavailable(.faceID)))
    }

    /// #194 design review: while the inbox is read only (its writer is the
    /// unsent one) no answer is on offer, whatever the biometrics or the
    /// pairing, and the read-only line says why; a request that is not
    /// answerable offers nothing, as ever. Not read only, the offer is the
    /// one it always was.
    @Test func aReadOnlyInboxOffersNoAnswer() {
        let biometries: [BiometricAvailability] = [.available(.faceID), .available(.touchID), .unavailable(.faceID), .unavailable(nil)]
        let keys: [PhoneKeyring.Health] = [.paired, .enrollmentChanged, .unpaired(.neverPaired), .unpaired(.unreadable)]
        let statuses: [RequestStatus] = Self.everyStatus + Self.everyResend
        for status in statuses {
            for biometry in biometries {
                for key in keys {
                    let offer: PendingRequestScreen.Offer = PendingRequestScreen.offer(for: status, biometry: biometry, key: key,
                                                                                       readOnly: true)
                    let expected: PendingRequestScreen.Offer = status.isAnswerable
                        ? PendingRequestScreen.Offer(answers: nil, caption: PendingRequestScreen.readOnlyLine) : .none
                    #expect(offer == expected, "\(status), \(biometry), \(key)")
                    #expect(!offer.offers(.allow) && !offer.offers(.deny))
                    #expect(PendingRequestScreen.offer(for: status, biometry: biometry, key: key, readOnly: false)
                            == PendingRequestScreen.offer(for: status, biometry: biometry, key: key), "\(status)")
                }
            }
        }
    }

    /// After iCloud left an answer unconfirmed, that answer alone is on
    /// offer, titled as sent again, with the biometric and the same hint;
    /// the other is not on offer at all (#154). Any other note keeps both
    /// answers under their own titles. A phone that cannot answer still
    /// offers none, and says why.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func afterAnUnconfirmedAnswerOnlyThatAnswerIsOfferedAgain(_ verdict: ApprovalWire.Verdict) {
        let other: ApprovalWire.Verdict = RequestAnsweringTests.other(verdict)
        let until: Date = Self.now.addingTimeInterval(540)
        let status: RequestStatus = .pending(until: until, note: .unconfirmed(verdict))
        for kind in BiometryKind.allCases {
            let offer: PendingRequestScreen.Offer = PendingRequestScreen.offer(for: status, biometry: .available(kind), key: .paired)
            #expect(offer == PendingRequestScreen.Offer(answers: kind, again: verdict, caption: nil))
            #expect(offer.offers(verdict) && !offer.offers(other))
            let title: String = PendingRequestScreen.title(verdict, kind, in: offer)
            #expect(title == "Send \(RequestStatus.name(verdict)) again with \(kind.name)")
        }
        let changed: PendingRequestScreen.Offer = PendingRequestScreen.offer(for: status, biometry: .available(.faceID),
                                                                             key: .enrollmentChanged)
        #expect(changed == PendingRequestScreen.Offer(answers: .faceID, again: verdict,
                                                      caption: PendingRequestScreen.enrollmentChanged(.faceID)))
        #expect(PendingRequestScreen.offer(for: status, biometry: .unavailable(.faceID), key: .paired)
                == PendingRequestScreen.Offer(answers: nil, caption: PendingRequestScreen.answersUnavailable(.faceID)))
        #expect(PendingRequestScreen.offer(for: status, biometry: .available(.faceID), key: .unpaired(.neverPaired))
                == PendingRequestScreen.Offer(answers: nil, caption: PendingRequestScreen.unpaired(.neverPaired, .faceID)))
        let notes: [RequestNote?] = [nil, .notConfirmed, .unsigned, .unsent]
        for note in notes {
            let both: PendingRequestScreen.Offer = PendingRequestScreen.offer(for: .pending(until: until, note: note),
                                                                              biometry: .available(.faceID), key: .paired)
            #expect(both == PendingRequestScreen.Offer(answers: .faceID, caption: nil), "\(String(describing: note))")
            #expect(both.offers(.allow) && both.offers(.deny))
            #expect(PendingRequestScreen.title(.allow, .faceID, in: both) == "Allow with Face ID")
            #expect(PendingRequestScreen.title(.deny, .faceID, in: both) == "Deny with Face ID")
        }
        #expect(!PendingRequestScreen.Offer.none.offers(.allow) && !PendingRequestScreen.Offer.none.offers(.deny))
    }

    /// "The dialog on your Mac stays open" is said only while an answer from
    /// here can still go out: never for a withdrawn prompt (the Mac may have
    /// closed it), nor once the phone's part is over.
    @Test func theFootnoteIsSaidOnlyWhileItIsTrue() {
        for status in Self.everyStatus {
            let expected: Bool = switch status {
            case .pending, .confirming, .sending: true
            case .sent, .answered, .expired, .withdrawn: false
            }
            #expect(PendingRequestScreen.showsFootnote(status) == expected, "\(status)")
        }
    }

    /// #194 polish: a read-only inbox's prompt has no footnote in any
    /// state: no answer goes out from here, and the read-only line already
    /// says to answer on the Mac. Not read only, the footnote is the one it
    /// always was.
    @Test func theFootnoteIsNotSaidWhileReadOnly() {
        let statuses: [RequestStatus] = Self.everyStatus + Self.everyResend
        var shownOtherwise: Int = 0
        for status in statuses {
            #expect(!PendingRequestScreen.showsFootnote(status, readOnly: true), "\(status)")
            let usual: Bool = PendingRequestScreen.showsFootnote(status)
            #expect(PendingRequestScreen.showsFootnote(status, readOnly: false) == usual, "\(status)")
            if usual { shownOtherwise += 1 }
        }
        #expect(shownOtherwise == 14, "not vacuous: every pending, confirming and sending state has it otherwise")
    }

    /// After iCloud left an answer unconfirmed it may have reached the Mac,
    /// whose dialog then closed: from the note on, and through a resend
    /// under way, the footnote says "if it is still open" (#154). Every
    /// other state that has a footnote keeps the usual words.
    @Test func afterAnUnconfirmedAnswerTheFootnoteNoLongerSaysTheDialogStaysOpen() {
        #expect(PendingRequestScreen.footnote == "The dialog on your Mac stays open, and you can answer it there instead.")
        #expect(PendingRequestScreen.unconfirmedFootnote
                == "If the dialog on your Mac is still open, you can answer it there instead.")
        let states: [RequestStatus] = Self.everyStatus + Self.everyResend
        var unconfirmed: Int = 0
        for status in states where PendingRequestScreen.showsFootnote(status) {
            let expected: String
            switch status {
            case .pending(_, .unconfirmed?), .confirming(_, afterUnconfirmed: true), .sending(_, afterUnconfirmed: true):
                expected = PendingRequestScreen.unconfirmedFootnote
                unconfirmed += 1
            case .pending, .confirming, .sending, .sent, .answered, .expired, .withdrawn:
                expected = PendingRequestScreen.footnote
            }
            #expect(PendingRequestScreen.footnoteText(status) == expected, "\(status)")
        }
        #expect(unconfirmed == 6, "both unconfirmed notes and the four resends under way")
    }

    /// A resend under way reads as any answer under way (the same line, no
    /// note, nothing on offer, the card live); only the footnote differs.
    @Test func aResendUnderWayReadsAsItsTwinButForTheFootnote() {
        let twins: [RequestStatus] = [.confirming(.allow), .confirming(.deny), .sending(.allow), .sending(.deny)]
        for (resend, twin) in zip(Self.everyResend, twins) {
            #expect(resend != twin && resend.afterUnconfirmed && !twin.afterUnconfirmed, "\(resend)")
            #expect(resend.line(at: Self.now, biometric: .faceID) == twin.line(at: Self.now, biometric: .faceID))
            #expect(resend.note(key: .paired) == nil && resend.answers.isEmpty && resend.resend == nil, "\(resend)")
            #expect(PendingRequestScreen.offer(for: resend, biometry: .available(.faceID), key: .paired) == .none)
            #expect(!PendingRequestScreen.mutesCard(resend) && PendingRequestScreen.showsFootnote(resend), "\(resend)")
            #expect(PendingRequestScreen.footnoteText(twin) == PendingRequestScreen.footnote, "\(twin)")
        }
    }

    /// Over the inbox's own states: the first answer under way keeps the
    /// usual footnote; once iCloud left it unconfirmed, the footnote says
    /// "if it is still open" and keeps saying so while the answer is sent
    /// again (its match asked for, its save under way) and after that
    /// resend comes back unconfirmed too. VoiceOver hears the note each time
    /// it comes, and nothing else on the way (#154, #422).
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aResendUnderWayKeepsTheUnconfirmedFootnote(_ verdict: ApprovalWire.Verdict) async {
        let clock: TestClock = TestClock()
        let gate: ScriptedBiometricGate = ScriptedBiometricGate()
        let writer: PeekingDecisionWriter = PeekingDecisionWriter(.unconfirmed)
        let inbox: RequestInbox = RequestInbox(writer: writer, biometrics: gate, keyring: RequestFixtures.pairedKeyring(),
                                               clock: { clock.now })
        let request: PendingRequest = RequestFixtures.request(1, createdAt: clock.now)
        inbox.receive([request])
        var seen: [RequestStatus] = []
        let look: () -> Void = { if let status = inbox.status(of: request.id) { seen.append(status) } }
        gate.during = look
        writer.during = look
        look()
        for _ in 0..<2 {
            switch verdict {
            case .allow: await inbox.allow(request.id)
            case .deny: await inbox.deny(request.id)
            }
            look()
        }
        let until: Date = request.expiresAt
        let unconfirmed: RequestStatus = .pending(until: until, note: .unconfirmed(verdict))
        let expected: [RequestStatus] = [
            .pending(until: until, note: nil), .confirming(verdict), .sending(verdict), unconfirmed,
            .confirming(verdict, afterUnconfirmed: true), .sending(verdict, afterUnconfirmed: true), unconfirmed,
        ]
        #expect(seen == expected)
        let usual: String = PendingRequestScreen.footnote
        let ifOpen: String = PendingRequestScreen.unconfirmedFootnote
        let footnotes: [String] = seen.map(PendingRequestScreen.footnoteText)
        #expect(footnotes == [usual, usual, usual, ifOpen, ifOpen, ifOpen, ifOpen])
        let spoken: [String?] = zip(seen, seen.dropFirst()).map { PendingRequestScreen.announcement(from: $0, to: $1, at: clock.now, key: inbox.keyHealth) }
        let note: String? = unconfirmed.note(key: inbox.keyHealth)?.spoken
        // AMENDED (#422, deliberate): told again as the resend comes back to it
        // (was: once, as it first appeared).
        #expect(spoken == [nil, nil, note, nil, nil, note])
    }

    /// Over the inbox's own states: a match that was refused, a key that did
    /// not sign and a save that failed are each told as they come, and told
    /// again when the next try comes to the same (#422).
    @Test(arguments: [RequestNote.notConfirmed, .unsigned, .unsent], ApprovalWire.Verdict.allCases)
    func aNoteIsToldEachTimeItComes(_ note: RequestNote, _ verdict: ApprovalWire.Verdict) async {
        let world = RequestAnsweringTests.World(confirms: note != .notConfirmed, outcome: .failed)
        if note == .unsigned { world.keys.enclave.forced = .notAuthorized }
        var seen: [RequestStatus] = []
        let look: () -> Void = { if let status = world.inbox.status(of: world.request.id) { seen.append(status) } }
        world.gate.during = look
        look()
        for _ in 0..<2 {
            await world.answer(verdict)
            look()
        }
        let until: Date = world.request.expiresAt
        let noted: RequestStatus = .pending(until: until, note: note)
        #expect(seen == [.pending(until: until, note: nil), .confirming(verdict), noted, .confirming(verdict), noted])
        let changes: [(RequestStatus, RequestStatus)] = Array(zip(seen, seen.dropFirst()))
        let key: PhoneKeyring.Health = world.inbox.keyHealth
        let says: PhoneLine? = noted.note(key: key)
        let spoken: [String?] = changes.map { PendingRequestScreen.announcement(from: $0, to: $1, at: world.clock.now, key: key) }
        #expect(says != nil && spoken == [nil, says?.spoken, nil, says?.spoken])
        let felt: [OutcomeFeel?] = changes.map { PendingRequestScreen.feel(from: $0, to: $1, at: world.clock.now, key: key) }
        let own: OutcomeFeel? = says.flatMap { OutcomeFeel($0, isConfirmation: false) }
        #expect(own != nil && felt == [nil, own, nil, own])
    }

    /// The glyphs exist in the system's set.
    @Test func theGlyphsAreSystemSymbols() {
        let tools = ApprovalTool.allCases.map { PendingRequestScreen.toolSymbol($0.rawValue) }
        for name in BiometryKind.allCases.map(\.symbol) + tools + [PendingRequestScreen.sentSymbol,
                                                                    PendingRequestScreen.toolSymbol("Other")] {
            #expect(UIImage(systemName: name) != nil, "\(name)")
        }
    }

    /// Every tool the Mac's gate can forward has a glyph of its own; a name
    /// it does not know gets the neutral tool mark, never a question mark
    /// (which reads as suspicion of an ordinary Edit or Write).
    @Test func eachForwardableToolHasItsOwnGlyph() {
        let symbols = ApprovalTool.allCases.map { PendingRequestScreen.toolSymbol($0.rawValue) }
        #expect(PendingRequestScreen.toolSymbol("Bash") == "terminal")
        #expect(!symbols.contains(PendingRequestScreen.otherToolSymbol))
        #expect(Set(symbols).count == ApprovalTool.allCases.count, "\(symbols)")
        for name in ["Other", "", "bash", "WebFetch"] {
            #expect(PendingRequestScreen.toolSymbol(name) == PendingRequestScreen.otherToolSymbol, "\(name)")
        }
        for symbol in symbols + [PendingRequestScreen.otherToolSymbol] {
            #expect(!symbol.contains("questionmark") && !symbol.contains("exclamationmark"), "\(symbol)")
        }
    }

    /// Every tool glyph has the filled form the theme draws, so none reads
    /// as a thin outline beside a filled one (an outline-only symbol keeps
    /// its outline under the fill variant).
    @Test(arguments: ThemeID.allCases)
    func everyToolGlyphHasTheThemesFilledForm(_ id: ThemeID) {
        #expect(id.theme.symbolVariant == .fill)
        let symbols = ApprovalTool.allCases.map { PendingRequestScreen.toolSymbol($0.rawValue) }
        for symbol in symbols + [PendingRequestScreen.otherToolSymbol] {
            #expect(UIImage(systemName: symbol + ".fill") != nil, "\(symbol) has no filled form")
        }
        // Not vacuous: the outlines the review saw have none.
        for outline in ["square.and.pencil", "pencil"] {
            #expect(UIImage(systemName: outline + ".fill") == nil, "\(outline)")
        }
    }

    // MARK: Sent, and the finished card

    /// Sent is a confirmation: its own glyph (a paper plane: it went out,
    /// nothing more) beside the words; no other state carries one.
    @Test func onlySentIsAConfirmation() {
        for status in Self.everyStatus {
            let expected: String? = if case .sent = status { "paperplane" } else { nil }
            #expect(PendingRequestScreen.confirmationSymbol(status) == expected, "\(status)")
        }
    }

    /// VoiceOver hears "Sent" once, as an answer goes out, Allow or Deny,
    /// in the Sent line's own words, and a note each time it comes, that is
    /// when the request carries one it did not carry just before, in the
    /// note's; no other change is announced, and no announcement claims the
    /// Mac acted. AMENDED (#422, deliberate): any note that comes (was: the
    /// unconfirmed note alone, as it first appeared, #154); a resend under way
    /// is a state like any other here.
    @Test func theSentStateIsAnnouncedOnceAndANoteAsItComes() {
        #expect(PendingRequestScreen.announcement(from: .sending(.allow), to: .sent(.allow), at: Self.now, key: .paired)
                == "Sent — Allow is saved; your Mac hasn't confirmed it")
        #expect(PendingRequestScreen.announcement(from: .sending(.deny), to: .sent(.deny), at: Self.now, key: .paired)
                == "Sent — Deny is saved; your Mac hasn't confirmed it")
        // The same notes with another end: a note that stands is not told again.
        let states: [RequestStatus] = Self.everyStatus + Self.everyResend + Self.everyNoteToAnotherEnd
        var told: [String: Int] = [:]
        for old in states {
            for new in states {
                let spoken = PendingRequestScreen.announcement(from: old, to: new, at: Self.now, key: .paired)
                if case .sent = new, old != new {
                    #expect(spoken?.hasPrefix("Sent — ") == true, "\(old) → \(new)")
                    #expect(spoken == new.line(at: Self.now).spoken, "\(old) → \(new)")
                } else if let note = new.note(key: .paired), note != old.note(key: .paired) {
                    #expect(spoken == note.spoken, "\(old) → \(new)")
                } else {
                    #expect(spoken == nil, "\(old) → \(new) is announced")
                }
                guard let spoken else { continue }
                told[spoken, default: 0] += 1
                for claim in ["Allowed", "Approved", "Denied", "Done"] {
                    #expect(!spoken.contains(claim), "\(old) → \(new) claims the Mac acted")
                }
            }
        }
        #expect(told.count == 7, "both Sent lines and the five notes: \(told)")
    }

    /// VoiceOver hears the unconfirmed note as it comes (the screen posts it
    /// at high priority, as it does Sent), so the owner learns only one
    /// answer is left to send; and again as a resend comes back to it (its
    /// match not given, or its save unconfirmed again). While the note stands
    /// it is not told again. AMENDED (#422, deliberate): told again after a
    /// resend (was: once, #154).
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func theUnconfirmedNoteIsAnnouncedEachTimeItComes(_ verdict: ApprovalWire.Verdict) {
        let until: Date = Self.now.addingTimeInterval(540)
        let unconfirmed: RequestStatus = .pending(until: until, note: .unconfirmed(verdict))
        let name: String = RequestStatus.name(verdict)
        let words: String = "Warning: Unconfirmed — \(name) may already have reached your Mac; only \(name) can be sent again"
        let firsts: [RequestStatus] = [.sending(verdict), .confirming(verdict), .pending(until: until, note: nil),
                                       .pending(until: until, note: .unsent)]
        for first in firsts {
            #expect(PendingRequestScreen.announcement(from: first, to: unconfirmed, at: Self.now, key: .paired) == words, "\(first)")
        }
        let backs: [RequestStatus] = [.sending(verdict, afterUnconfirmed: true), .confirming(verdict, afterUnconfirmed: true)]
        for back in backs {
            #expect(PendingRequestScreen.announcement(from: back, to: unconfirmed, at: Self.now, key: .paired) == words, "\(back)")
        }
        let later: RequestStatus = .pending(until: until.addingTimeInterval(-60), note: .unconfirmed(verdict))
        for standing in [unconfirmed, later] {
            #expect(PendingRequestScreen.announcement(from: standing, to: unconfirmed, at: Self.now, key: .paired) == nil, "\(standing)")
        }
        let nexts: [RequestStatus] = [.confirming(verdict, afterUnconfirmed: true), .sending(verdict, afterUnconfirmed: true),
                                      .answered, .expired, .withdrawn]
        for next in nexts {
            #expect(PendingRequestScreen.announcement(from: unconfirmed, to: next, at: Self.now, key: .paired) == nil, "\(next)")
        }
    }

    /// Once no answer can go out, the card lies flat in the secondary ink;
    /// while one can, it is live. The same states drop the footnote.
    @Test func aFinishedCardLiesFlat() {
        for status in Self.everyStatus {
            let expected: Bool = switch status {
            case .pending, .confirming, .sending: false
            case .sent, .answered, .expired, .withdrawn: true
            }
            #expect(PendingRequestScreen.mutesCard(status) == expected, "\(status)")
            #expect(PendingRequestScreen.mutesCard(status) == !PendingRequestScreen.showsFootnote(status), "\(status)")
        }
    }

    // MARK: The input's box

    /// The box is as tall as the input up to a third of the screen; a
    /// taller input scrolls inside it (and says so), so the state line and
    /// the answers below it are never pushed past two thirds of the screen
    /// by the input.
    @Test func theInputBoxStopsAtItsShareOfTheScreen() {
        let screen: CGFloat = 690
        let cap = screen * PendingRequestScreen.inputShare
        #expect(PendingRequestScreen.inputShare > 0 && PendingRequestScreen.inputShare <= 0.4)
        #expect(PendingRequestScreen.inputBoxHeight(input: 66, screen: screen) == 66)
        #expect(PendingRequestScreen.inputBoxHeight(input: cap, screen: screen) == cap)
        #expect(PendingRequestScreen.inputBoxHeight(input: 30_000, screen: screen) == cap)
        #expect(!PendingRequestScreen.inputScrolls(input: 66, screen: screen))
        #expect(!PendingRequestScreen.inputScrolls(input: cap, screen: screen))
        #expect(PendingRequestScreen.inputScrolls(input: cap + 1, screen: screen))
        // Before the first layout: no frame yet, and nothing said.
        #expect(PendingRequestScreen.inputBoxHeight(input: nil, screen: screen) == nil)
        #expect(!PendingRequestScreen.inputScrolls(input: nil, screen: screen))
        #expect(PendingRequestScreen.inputBoxHeight(input: 500, screen: nil) == 500)
        for height in stride(from: 0, through: 40_000, by: 250) {
            let box = PendingRequestScreen.inputBoxHeight(input: CGFloat(height), screen: screen) ?? .infinity
            #expect(box <= screen * PendingRequestScreen.inputShare, "\(height)")
        }
    }

    /// VoiceOver hears the tool, the project and the input, verbatim.
    /// AMENDED (#334): the command decoded from the copy, never the copy.
    @Test func theCardIsSpokenInFull() {
        let request = FixtureRequests.request(createdAt: Self.now)
        #expect(PendingRequestScreen.spoken(request, FixtureRequests.decoded)
                == "Bash permission prompt, project napcat. Command: git status --short")
    }

    // MARK: The redraw schedule

    @Test func theScreenRedrawsEachMinuteAndAtTheClose() {
        let until = Self.now.addingTimeInterval(150)
        #expect(PendingRequestSheet.schedule(now: Self.now, until: until)
                == [Self.now, until.addingTimeInterval(-120), until.addingTimeInterval(-60), until])
        #expect(PendingRequestSheet.schedule(now: Self.now, until: Self.now.addingTimeInterval(30))
                == [Self.now, Self.now.addingTimeInterval(30)])
        #expect(PendingRequestSheet.schedule(now: Self.now, until: Self.now) == [Self.now])
        #expect(PendingRequestSheet.schedule(now: Self.now, until: nil) == [Self.now])
        // Opened exactly on a whole minute: its reading changes just after
        // now, so now is a mark too.
        #expect(PendingRequestSheet.schedule(now: Self.now, until: Self.now.addingTimeInterval(120))
                == [Self.now, Self.now, Self.now.addingTimeInterval(60), Self.now.addingTimeInterval(120)])
    }

    // MARK: The sheet's clock

    /// A sheet clock on `clock`: each wait is noted, `during` runs in it,
    /// and it ends exactly on the moment waited for (the hard case: a
    /// reading holds through its mark). A clock still waiting after
    /// `stuck` waits is cut off (no window has more than eleven marks).
    static func sheetClock(_ clock: TestClock, waits: Notes<Date>, stuck: Int = 32,
                           during: (@Sendable (Date) async -> Void)? = nil) -> SheetClock {
        SheetClock(now: { clock.now }) { moment in
            waits.note(moment)
            if waits.all.count > stuck { throw CancellationError() }
            await during?(moment)
            clock.set(moment)
        }
    }

    /// What the open screen shows: its state line and the answers it offers.
    struct Reading: Equatable {
        let line: PhoneLine
        let offer: PendingRequestScreen.Offer
    }

    static func reading(_ inbox: RequestInbox, _ id: PromptID, at moment: Date) -> Reading? {
        guard let status = inbox.status(of: id, at: moment) else { return nil }
        return Reading(line: status.line(at: moment),
                       offer: PendingRequestScreen.offer(for: status, biometry: inbox.biometry, key: inbox.keyHealth,
                                                         readOnly: inbox.isReadOnly))
    }

    /// Runs the open sheet's clock for `id` to its end, as the sheet does:
    /// the moments drawn and the waits in between.
    static func follow(_ inbox: RequestInbox, _ id: PromptID, on clock: SheetClock) async -> [Date] {
        var drawn: [Date] = []
        await PendingRequestSheet.follow(clock: clock, closes: { PendingRequestSheet.closes(inbox, id, at: $0) },
                                         redraw: { drawn.append($0) })
        return drawn
    }

    static let answerable = PendingRequestScreen.Offer(answers: .faceID, caption: nil)

    /// The review's case: opened with 70 s left, the screen reads "1 min",
    /// turns into the under-a-minute warning as the last minute starts, and
    /// flips to Expired with its answers gone as the window closes; then its
    /// clock stops. Nothing is touched, nothing reopens.
    @Test func anOpenScreenWarnsAndExpiresOnItsOwn() async throws {
        let clock = TestClock()
        let inbox = RequestFixtures.inbox(clock)
        let request = RequestFixtures.request(1, createdAt: clock.now, window: 70)
        inbox.receive([request])
        let until = clock.now.addingTimeInterval(70)
        let waits = Notes<Date>()
        let drawn = await Self.follow(inbox, request.id, on: Self.sheetClock(clock, waits: waits))
        #expect(waits.all == [until.addingTimeInterval(-60), until])
        try #require(drawn.count == 3)
        let readings = drawn.map { Self.reading(inbox, request.id, at: $0) }
        #expect(readings.map(\.?.line) == [
            PhoneLine(text: "Pending — expires in 1 min", severity: .nominal),
            PhoneLine(text: "Pending — expires in under a minute", severity: .warning),
            PhoneLine(text: "Expired — only your Mac can answer it now", severity: .info),
        ])
        #expect(readings.map(\.?.offer) == [Self.answerable, Self.answerable, PendingRequestScreen.Offer.none])
        // Each change is drawn as it happens, not a moment later.
        #expect(drawn[1] > until.addingTimeInterval(-60) && drawn[1] < until.addingTimeInterval(-59.999))
        #expect(drawn[2] > until && drawn[2] < until.addingTimeInterval(0.001))
    }

    /// Any window: the clock wakes exactly at the schedule's marks, every
    /// wake changes what is drawn, what is drawn holds until the next wake
    /// (never a stale minute, never a live answer past the close), and the
    /// last drawing is Expired, with no answers, after which it stops.
    @Test(arguments: [600.0, 599.5, 150, 120, 70, 60, 59.5, 1, 0.25])
    func theScreenFollowsTheWindowToItsClose(_ window: TimeInterval) async throws {
        let clock = TestClock()
        let inbox = RequestFixtures.inbox(clock)
        let request = RequestFixtures.request(1, createdAt: clock.now, window: window)
        inbox.receive([request])
        let open = clock.now
        let waits = Notes<Date>()
        let drawn = await Self.follow(inbox, request.id, on: Self.sheetClock(clock, waits: waits))
        #expect(waits.all == Array(PendingRequestSheet.schedule(now: open, until: open.addingTimeInterval(window)).dropFirst()))
        try #require(drawn.count == waits.all.count + 1)
        let readings = try drawn.map { try #require(Self.reading(inbox, request.id, at: $0)) }
        for (index, wake) in waits.all.enumerated() {
            let justBefore = Date(timeIntervalSinceReferenceDate: wake.timeIntervalSinceReferenceDate.nextDown)
            if justBefore >= drawn[index] {
                #expect(Self.reading(inbox, request.id, at: justBefore) == readings[index], "stale before \(wake)")
            }
            #expect(readings[index + 1] != readings[index], "a wake at \(wake) changed nothing")
        }
        #expect(readings.dropLast().allSatisfy { $0.offer == Self.answerable })
        #expect(readings.last == Reading(line: RequestStatus.expired.line(at: open), offer: .none))
    }

    /// A final state never changes again, so its screen keeps no clock:
    /// Sent, Answered, Expired and Withdrawn are drawn once and nothing waits.
    @Test func aFinalScreenKeepsNoClock() async {
        let clock = TestClock()
        let sent = RequestFixtures.inbox(clock)
        let answered = RequestInbox(writer: RecordingDecisionWriter(.alreadyAnswered), biometrics: ScriptedBiometricGate(),
                                    keyring: RequestFixtures.pairedKeyring(), clock: { clock.now })
        let request = RequestFixtures.request(1, createdAt: clock.now)
        for inbox in [sent, answered] {
            inbox.receive([request])
            await inbox.deny(request.id)
        }
        let withdrawn = RequestFixtures.inbox(clock)
        withdrawn.receive([request])
        withdrawn.withdraw(request.id)
        let expired = RequestFixtures.inbox(clock)
        expired.receive([RequestFixtures.request(1, createdAt: clock.now, window: 0.5)])
        clock.advance(1)
        let expected: [RequestStatus] = [.sent(.deny), .answered, .withdrawn, .expired]
        for (inbox, status) in zip([sent, answered, withdrawn, expired], expected) {
            #expect(inbox.status(of: request.id, at: clock.now) == status)
            let waits = Notes<Date>()
            let drawn = await Self.follow(inbox, request.id, on: Self.sheetClock(clock, waits: waits))
            #expect(drawn == [clock.now], "\(status)")
            #expect(waits.all.isEmpty, "\(status) keeps a clock")
        }
    }

    /// An answer sent while the clock waits ends it at that wake: the Sent
    /// screen is drawn, and nothing waits after it.
    @Test func aScreenAnsweredWhileWaitingStopsItsClock() async throws {
        let clock = TestClock()
        let inbox = RequestFixtures.inbox(clock)
        let request = RequestFixtures.request(1, createdAt: clock.now)
        inbox.receive([request])
        let waits = Notes<Date>()
        let answering = Self.sheetClock(clock, waits: waits) { _ in await inbox.deny(request.id) }
        let drawn = await Self.follow(inbox, request.id, on: answering)
        #expect(waits.all.count == 1)
        #expect(drawn.count == 2)
        #expect(Self.reading(inbox, request.id, at: try #require(drawn.last))?.line.text
                == "Sent — Deny is saved; your Mac hasn't confirmed it")
    }

    /// Closing the sheet cancels its clock: the wait under way ends at once
    /// and nothing is drawn after it.
    @Test func closingTheSheetStopsItsClock() async {
        let clock = TestClock()
        let inbox = RequestFixtures.inbox(clock)
        let request = RequestFixtures.request(1, createdAt: clock.now)
        inbox.receive([request])
        let waits = Notes<Date>()
        let drawn = Notes<Date>()
        let waiting = SheetClock(now: { clock.now }) { moment in
            waits.note(moment)
            try await Task.sleep(for: .seconds(3_600))
        }
        let open = Task {
            await PendingRequestSheet.follow(clock: waiting, closes: { PendingRequestSheet.closes(inbox, request.id, at: $0) },
                                             redraw: { drawn.note($0) })
        }
        for _ in 0..<10_000 where waits.all.isEmpty { await Task.yield() }
        #expect(waits.all.count == 1, "the clock is waiting")
        open.cancel()
        await open.value
        #expect(drawn.all.count == 1)
        #expect(waits.all.count == 1)
    }

    /// The sheet draws at the moment its clock keeps (never a moment of its
    /// own), keeps that clock in a task (which SwiftUI cancels as the sheet
    /// closes) and no longer leans on a timeline view.
    static func clockFailures(sheet: String) -> [String] {
        let code = SettingsReachabilityTests.flat(sheet)
        var failures: [String] = []
        // AMENDED (#451, deliberate): the task of the page inside the sheet, which
        // names the sheet's functions by its type (was: the sheet's own task, by
        // `Self`).
        for shape in [".task { await PendingRequestSheet.follow(clock: clock, closes: { PendingRequestSheet.closes(inbox, id, at: $0) }, redraw: { now = $0 }) }",
                      "inbox.status(of: id, at: now)", "status: status, now: now,", "@State private var now: Date",
                      "_now = State(initialValue: clock.now())"]
        where !code.contains(shape) {
            failures.append("the sheet lost '\(shape)'")
        }
        for token in ["TimelineView", "Date()", "Date.now", "withAnimation"] where code.contains(token) {
            failures.append("'\(token)' in the sheet — it draws at its clock's moment, at once")
        }
        return failures
    }

    @Test func theSheetDrawsAtItsClocksMoment() throws {
        let sheet = try Self.code(Self.sheetFile)
        #expect(Self.clockFailures(sheet: sheet).isEmpty, "\(Self.clockFailures(sheet: sheet))")
        let mutants: [(String, String)] = [
            // AMENDED (#451, deliberate): `PendingRequestSheet.follow` (was:
            // `Self.follow`).
            ("no clock", sheet.replacingOccurrences(of: "        .task { await PendingRequestSheet.follow(", with: "        .onAppear { _ = (")),
            ("its own moment", sheet.replacingOccurrences(of: "inbox.status(of: id, at: now)", with: "inbox.status(of: id, at: Date())")),
            ("a timeline again", sheet.replacingOccurrences(of: "            ZStack {", with: "            TimelineView(.everyMinute) { _ in")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != sheet, "canary '\(name)' did not apply")
            #expect(!Self.clockFailures(sheet: mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: The launch argument

    @Test func theRequestArgumentOpensAFixturePromptAndNothingElse() {
        for state in FixtureRequestState.allCases {
            let options = LaunchOptions { $0 == LaunchOptions.requestKey ? state.rawValue : nil }
            #expect(options.request == state)
            #expect(options.fixtureRequested == false, "it leaves the alert list's source alone")
            var expected = LaunchOptions()
            expected.request = state
            #expect(options == expected)
        }
        #expect(LaunchOptions { $0 == LaunchOptions.requestKey ? "approved" : nil } == LaunchOptions())
        #expect(LaunchOptions().request == nil)
    }

    /// Each fixture state is the state it names, and answers go nowhere.
    @Test(arguments: FixtureRequestState.allCases)
    func eachFixtureInboxIsInItsState(_ state: FixtureRequestState) {
        let inbox = FixtureRequests.inbox(state, now: Self.now, biometrics: ScriptedBiometricGate(),
                                          clock: { Self.now })
        let status = inbox.status(of: FixtureRequests.id)
        switch state {
        case .pending:
            #expect(status?.isAnswerable == true)
            #expect(inbox.keyHealth == .paired)
        case .expired: #expect(status == .expired)
        case .withdrawn: #expect(status == .withdrawn)
        case .unpaired:
            #expect(status?.isAnswerable == true)
            #expect(inbox.keyHealth == .unpaired(.neverPaired))
        case .changed:
            #expect(status?.isAnswerable == true)
            #expect(inbox.keyHealth == .enrollmentChanged)
        }
    }

    // MARK: The wiring (source locks)

    static let appDir = CloudKitStructureTests.appDir
    static let screenFile = "\(appDir)/Screen/PendingRequestScreen.swift"
    static let sheetFile = "\(appDir)/Screen/PendingRequestSheet.swift"

    static func code(_ path: String) throws -> String {
        let app = try CloudKitStructureTests.swiftFiles(under: appDir)
        return try #require(app.first { $0.path == path }).text
    }

    /// The screen offers answers only through `offer(for:biometry:)`, both
    /// or neither (each asks for the match), hands them to its two closures
    /// and never reaches the inbox, the writer or the gate itself; the sheet
    /// routes Allow to `inbox.allow` and Deny to `inbox.deny`, nothing else.
    /// AMENDED (#154): each answer is drawn only while the offer holds it
    /// (`offers(_:)`), so after iCloud left an answer unconfirmed the other
    /// is not drawn at all.
    /// AMENDED (#422): the sheet tells VoiceOver nothing of its own.
    static func wiringFailures(screen: String, sheet: String) -> [String] {
        let screenCode = SettingsReachabilityTests.flat(screen)
        let sheetCode = SettingsReachabilityTests.flat(sheet)
        var failures: [String] = []
        for token in ["inbox", "DecisionWriter", "writer", "BiometricGate", "confirm(", "LocalAuthentication"]
        where screenCode.contains(token) {
            failures.append("'\(token)' in the screen — it only hands answers to its closures")
        }
        let shapes: [String] = [offerShape, allowOfferShape, denyOfferShape, denyPlaceShape, readOnlyOfferShape, targetShape]
        for shape in shapes where !screenCode.contains(shape) {
            failures.append("the screen lost '\(shape)'")
        }
        // AMENDED (#422, deliberate): two gated buttons and no other (was: two
        // plain ones and no other).
        if CloudKitStructureTests.occurrences(of: "GatedButton(", in: screenCode) != 2
            || CloudKitStructureTests.hits(#"(?<!Gated)Button\s*\("#, in: screenCode) {
            failures.append("the screen must hold exactly the two answers")
        }
        for shape in ["allow: { Task { await inbox.allow(id) } }", "deny: { Task { await inbox.deny(id) } }", readOnlySheetShape]
        where !sheetCode.contains(shape) {
            failures.append("the sheet lost '\(shape)'")
        }
        for token in ["writer", "confirm(", "DecisionWriter"] where sheetCode.contains(token) {
            failures.append("'\(token)' in the sheet — answers go through the inbox only")
        }
        if sheetCode.contains("AccessibilityNotification") {
            failures.append("an announcement in the sheet — what VoiceOver is told of a prompt is the screen's one site")
        }
        return failures
    }

    /// Each answer drawn only while the offer holds it (#154).
    /// AMENDED (#194 design review): the offer is told whether the inbox is
    /// read only, and says so before anything else is weighed.
    /// AMENDED (#422, deliberate): each answer stands behind the gate, for
    /// this prompt and the command drawn, over its own place; the offer is
    /// computed once, and the reason there are none stands under the state
    /// (`compositionShapes`) (was: two plain buttons under that line).
    static let offerShape: String = "private var offer: Offer { "
        + "Self.offer(for: status, biometry: biometry, key: key, readOnly: readOnly) }"
    static let gateHead: String = "GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: "
    static let allowOfferShape: String = "@ViewBuilder private var offered: some View { let offer = offer "
        + "if let kind = offer.answers { if offer.offers(.allow) { " + gateHead + "allow)"
    static let denyOfferShape: String = ".accessibilityHint(Self.answerHint(kind)) .over(place: 0) } if offer.offers(.deny) { " + gateHead + "deny)"
    static let denyPlaceShape: String = ".accessibilityHint(Self.answerHint(kind)) .over(place: 1) } } }"
    /// What the gate knows an answer is for: this prompt's own ID (#422).
    static let targetShape: String = "private var target: [UInt8] { Array(request.id.hex.utf8) }"
    static let readOnlyOfferShape: String = "guard status.isAnswerable else { return .none } "
        + "if readOnly { return Offer(answers: nil, caption: readOnlyLine) } if case .unpaired(let reason) = key {"
    /// AMENDED (#422, deliberate): the sheet hands in how many others wait and
    /// what an answer takes a touch on, between the two (was: the answers
    /// right after the read-only fact).
    static let readOnlySheetShape: String = "key: inbox.keyHealth, readOnly: inbox.isReadOnly, "
        + "waiting: inbox.pendingRequests.filter { $0.id != id }.count, "
        + "terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active), allow:"

    @Test func theAnswersGoThroughTheInboxOnly() throws {
        let screen = try Self.code(Self.screenFile)
        let sheet = try Self.code(Self.sheetFile)
        #expect(Self.wiringFailures(screen: screen, sheet: sheet).isEmpty, "\(Self.wiringFailures(screen: screen, sheet: sheet))")
        let mutants: [(String, String, String)] = [
            ("Allow wired to Deny", screen, sheet.replacingOccurrences(of: "allow: { Task { await inbox.allow(id) } }",
                                                                      with: "allow: { Task { await inbox.deny(id) } }")),
            ("the screen writes", screen + "\nlet w: (any DecisionWriter)? = nil", sheet),
            ("answers offered always", screen.replacingOccurrences(of: "if let kind = offer.answers {",
                                                                   with: "if let kind = Optional(BiometryKind.faceID) {"), sheet),
            ("Deny outside the offer", screen.replacingOccurrences(
                of: "            }\n            if offer.offers(.deny) {\n                " + Self.gateHead + "deny) {",
                with: "            }\n        }\n        if true {\n            if offer.offers(.deny) {\n                " + Self.gateHead + "deny) {"),
             sheet),
            ("a third button", screen + "\nlet b = Button(action: {}) { Text(\"x\") }", sheet),
            // #422: the gate, the places, and what the sheet hands in.
            ("an answer beside the gate", screen.replacingOccurrences(of: Self.gateHead + "deny) {", with: "Button(action: deny) {"), sheet),
            ("Deny over Allow's place", screen.replacingOccurrences(of: ".over(place: 1)", with: ".over(place: 0)"), sheet),
            ("the gate told of another command", screen.replacingOccurrences(of: "bytes: Array(decoded.command.utf8), terms: terms, action: allow",
                                                                             with: "bytes: [], terms: terms, action: allow"), sheet),
            ("the gate told of no prompt", screen.replacingOccurrences(of: "        Array(request.id.hex.utf8)\n", with: "        []\n"), sheet),
            ("the app always active", screen, sheet.replacingOccurrences(of: "isActive: scenePhase == .active", with: "isActive: true")),
            ("the open prompt counted", screen, sheet.replacingOccurrences(of: "inbox.pendingRequests.filter { $0.id != id }.count",
                                                                           with: "inbox.pendingRequests.count")),
            // #154: each answer drawn only while the offer holds it.
            ("Deny drawn whatever the offer", screen.replacingOccurrences(of: "if offer.offers(.deny) {", with: "if true {"), sheet),
            ("Allow drawn whatever the offer", screen.replacingOccurrences(of: "if offer.offers(.allow) {", with: "if true {"), sheet),
            ("Deny drawn on Allow's offer", screen.replacingOccurrences(of: "if offer.offers(.deny) {", with: "if offer.offers(.allow) {"),
             sheet),
            // #194 design review: the read-only inbox offers no answer.
            ("the offer not told it is read only", screen.replacingOccurrences(
                of: "key: key, readOnly: readOnly)", with: "key: key)"), sheet),
            ("the read-only check dropped", screen.replacingOccurrences(
                of: "        if readOnly { return Offer(answers: nil, caption: readOnlyLine) }\n", with: ""), sheet),
            ("the read-only check after the pairing's", screen.replacingOccurrences(
                of: "        if readOnly { return Offer(answers: nil, caption: readOnlyLine) }\n"
                    + "        if case .unpaired(let reason) = key { return Offer(answers: nil, caption: unpaired(reason, biometry.kind)) }\n",
                with: "        if case .unpaired(let reason) = key { return Offer(answers: nil, caption: unpaired(reason, biometry.kind)) }\n"
                    + "        if readOnly { return Offer(answers: nil, caption: readOnlyLine) }\n"), sheet),
            ("the sheet never read only", screen, sheet.replacingOccurrences(
                of: "readOnly: inbox.isReadOnly", with: "readOnly: false")),
            ("an announcement of the sheet's own", screen, sheet.replacingOccurrences(
                of: "NavigationStack {", with: "let _ = AccessibilityNotification.Announcement(\"Sent\").post()\nNavigationStack {")),
        ]
        for (name, mutantScreen, mutantSheet) in mutants {
            #expect(mutantScreen != screen || mutantSheet != sheet, "canary '\(name)' did not apply")
            #expect(!Self.wiringFailures(screen: mutantScreen, sheet: mutantSheet).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    /// #194 design review: read only is ONE fact about the writer, never a
    /// flag of its own that could drift from it. The inbox computes it from
    /// its writer's type alone; the sheet hands the screen exactly that
    /// (`theAnswersGoThroughTheInboxOnly` pins the hand-off and the offer's
    /// use of it); nothing else reads it; and the unsent writer is named by
    /// its declaration, the live inbox's construction and this fact alone.
    /// AMENDED (#194 polish, security I1): and the inbox's own answerable
    /// check reads it first, so Allow and Deny refuse while it holds
    /// (`RecordPathStructureTests` pins that check whole).
    /// AMENDED (#300, the answer switch): the live inbox's construction of
    /// the unsent writer is now in its writer function, the one the answer
    /// switch picks by (`RecordPathStructureTests` lock 2 pins it whole);
    /// the fact and its readers are unchanged.
    static let inboxFile: String = "\(appDir)/Model/RequestInbox.swift"
    static let readOnlyFact: String = "var isReadOnly: Bool { writer is UnsentDecisionWriter }"
    static let readOnlyRefusal: String = "if isReadOnly { return false }"
    static let readOnlySites: [String: Int] = CloudKitStructureTests.appSites([
        "Model/RequestInbox.swift": [readOnlyFact: 1, readOnlyRefusal: 1],
        "Screen/PendingRequestSheet.swift": ["key: inbox.keyHealth, readOnly: inbox.isReadOnly,": 1],
    ])
    static let unsentWriterSites: [String: Int] = CloudKitStructureTests.appSites([
        "Model/PhoneDecision.swift": ["struct UnsentDecisionWriter: DecisionWriter {": 1],
        "Model/RequestInbox.swift": [readOnlyFact: 1,
                                     "guard answersOn, let database else { return UnsentDecisionWriter() }": 1],
    ])

    static func readOnlyFailures(_ app: [CloudKitStructureTests.Source]) -> [String] {
        let code: [CloudKitStructureTests.Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures: [String] = []
        if !SettingsReachabilityTests.flat(code.first { $0.path == inboxFile }?.text ?? "").contains(readOnlyFact) {
            failures.append("the inbox lost '\(readOnlyFact)'")
        }
        failures += CloudKitStructureTests.appSiteFailures(#"\bisReadOnly\b"#, in: code, allowed: readOnlySites,
                                                           rule: "read only is the writer's one fact, handed to the screen "
                                                            + "and held by the inbox's answers alone")
        failures += CloudKitStructureTests.appSiteFailures(#"\bUnsentDecisionWriter\b"#, in: code, allowed: unsentWriterSites,
                                                           rule: "the unsent writer is the live inbox's, and read only follows it")
        return failures
    }

    @Test func readOnlyIsTheWritersOneFact() throws {
        let app: [CloudKitStructureTests.Source] = try CloudKitStructureTests.swiftFiles(under: Self.appDir)
        #expect(Self.readOnlyFailures(app).isEmpty, "\(Self.readOnlyFailures(app))")
        func mutate(_ path: String, _ transform: (String) -> String) -> [CloudKitStructureTests.Source] {
            app.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
        }
        let sheet: String = Self.sheetFile
        let mutants: [(String, [CloudKitStructureTests.Source])] = [
            ("a stored flag", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: Self.readOnlyFact, with: "var isReadOnly = true") }),
            ("another writer's type", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: "writer is UnsentDecisionWriter }", with: "writer is FixtureDecisionWriter }") }),
            ("read only beside the writer", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: Self.readOnlyFact, with: "var isReadOnly: Bool { answersOff }") }),
            ("a second reader", mutate("\(Self.appDir)/Screen/ReceiverScreen.swift") {
                $0 + "\n@MainActor func spare(_ i: RequestInbox) -> Bool { i.isReadOnly }" }),
            ("the sheet told something else", mutate(sheet) {
                $0.replacingOccurrences(of: "readOnly: inbox.isReadOnly,", with: "readOnly: !inbox.isReadOnly,") }),
            ("the unsent writer named elsewhere", mutate("\(Self.appDir)/Fixtures/FixtureRequests.swift") {
                $0.replacingOccurrences(of: "RequestInbox(writer: FixtureDecisionWriter(),", with: "RequestInbox(writer: UnsentDecisionWriter(),") }),
            // #194 polish (security I1): the inbox's own refusal.
            ("the inbox answers while read only", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: "        " + Self.readOnlyRefusal + "\n", with: "") }),
            ("the refusal turned around", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: Self.readOnlyRefusal, with: "if !isReadOnly { return false }") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.readOnlyFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match control: a doc comment naming the fact.
        #expect(Self.readOnlyFailures(mutate(Self.inboxFile) {
            $0 + "\n/// never isReadOnly = true, never another UnsentDecisionWriter\n"
        }).isEmpty)
    }

    /// The fact, over the inbox: only the unsent writer makes it read only;
    /// every other writer, the fixtures' included (a fixture launch still
    /// answers), leaves the answers on offer.
    @Test func onlyTheUnsentWriterMakesTheInboxReadOnly() {
        let keyring: PhoneKeyring = RequestFixtures.pairedKeyring()
        let writers: [(any DecisionWriter, Bool)] = [(UnsentDecisionWriter(), true), (RecordingDecisionWriter(), false),
                                                     (FixtureDecisionWriter(), false), (PeekingDecisionWriter(.saved), false)]
        for (writer, readOnly) in writers {
            let inbox: RequestInbox = RequestInbox(writer: writer, biometrics: ScriptedBiometricGate(), keyring: keyring)
            #expect(inbox.isReadOnly == readOnly, "\(type(of: writer))")
        }
        #expect(!FixtureRequests.inbox(.pending, now: Self.now, biometrics: ScriptedBiometricGate()).isReadOnly)
    }

    static let buttonStyleFile = "\(appDir)/Screen/RequestButtonStyle.swift"

    /// The footnote in the words its state calls for (#154).
    /// AMENDED (#194 polish): and none while the inbox is read only.
    static let footnoteShape: String = "if Self.showsFootnote(status, readOnly: readOnly) { Text(Self.footnoteText(status))"

    /// What the review asked of the screen, as its source says it:
    ///
    /// - the input is drawn once, marked (`VisibleWhitespace`) and in
    ///   chunks (one text holding all of a long input draws blank at large
    ///   sizes), in a lazy stack that redraws only when the input or its
    ///   tone changes, never as bare text; VoiceOver still reads it verbatim
    ///   from the card's label;
    /// - it sits in its own scroll box, framed to `inputBoxHeight`, with the
    ///   long-input line under it, and nothing else in the box: the answers
    ///   and the state line follow the card in the screen's stack, so a
    ///   long input never pushes them out of reach;
    /// - a finished card lies flat (no shadow) with its glyph in the
    ///   secondary ink;
    /// - the tool's glyph is drawn over the layout, on the tool name's
    ///   baseline, so a tall glyph never moves the name;
    /// - Sent gets its confirmation glyph, and the change to Sent is
    ///   announced to VoiceOver at high priority;
    /// - both answers carry the biometric's name (each asks for the match),
    ///   and the unavailable line names this phone's biometric;
    ///   AMENDED (#442, deliberate): each carries its own answer's glyph, from
    ///   the one function of the verdict that its place reads too (was: the
    ///   biometric's glyph on both);
    ///   AMENDED (#154): each is titled through `title(_:_:in:)`, so the
    ///   one answer offered again after an unconfirmed save says so;
    /// - the answers' height comes from the theme's touch target;
    /// - AMENDED (the #154 design review): the footnote's words come from
    ///   `footnoteText(_:)`, so after an unconfirmed save it no longer says
    ///   the dialog on the Mac stays open;
    /// - AMENDED (#194 polish): the footnote is told whether the inbox is
    ///   read only, and is not said while it is.
    /// - AMENDED (#334): the box draws the command the inbox decoded from
    ///   the copy, never the copy; the card's label hands VoiceOver that
    ///   command; the lines that say its timeout and a run in the background
    ///   stand under the box, in the card, and never inside the box.
    /// - AMENDED (#422, deliberate): the answers come right after the card,
    ///   and the note, the state line, the reason there are none (or why one
    ///   may fail) and the number of waiting prompts after them, so nothing
    ///   that comes moves an answer (was: the note and the state line over
    ///   the answers); the answers' places are kept, each measured with every
    ///   title its answer can carry, from the one list the answer on offer is
    ///   titled from; and the answers are on offer once the card has its
    ///   height. The lines after the answers stand as one group, the last in
    ///   the page's stack, and the room it keeps is on it alone, written at
    ///   one site, in its own reading's action.
    /// - AMENDED (#442, deliberate): the page is one container for VoiceOver,
    ///   and the card, the note, the state line and the reason there are no
    ///   answers each carry a reading priority; the lines' order on the screen
    ///   is as it was (was: read in the order they are drawn).
    static let compositionShapes = [
        "VStack(alignment: .leading, spacing: theme.rowGap) { promptCard answers VStack(alignment: .leading, spacing: theme.rowGap) { "
            // AMENDED (#442, deliberate): each line with its reading priority
            // (was: the lines alone).
            // AMENDED (#453, deliberate): the note for where the pairing stands,
            // here, in the announcement below and in the canary that moves it
            // (was: one note for every state).
            + "if let note = status.note(key: key) { CaptionLine(line: note) .accessibilitySortPriority(Self.readingPriority(note)) } "
            + "stateLine .accessibilitySortPriority(Self.readingPriority(status.line(at: now, biometric: biometry.kind))) "
            + "if let caption = offer.caption { CaptionLine(line: caption) .outcomeLines(offer.answers == nil) "
            + ".accessibilitySortPriority(Self.readingPriority(caption)) } "
            + "if let line = Self.moreWaiting(waiting) { CaptionLine(line: line) .outcomeLines(false) } "
            + "if Self.showsFootnote(status, readOnly: readOnly) {",
        ".fixedSize(horizontal: false, vertical: true) } } .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading) "
            + ".onGeometryChange(for: LinesHeight.self) { [textSize, keeps = keptPlaces != nil] lines in "
            + "LinesHeight(height: lines.size.height, width: lines.size.width, textSize: textSize, placesAreKept: keeps) } "
            + "action: { linesRoom = Self.keptRoom(after: $0, before: linesRoom) } "
            + ".frame(minHeight: keptPlaces != nil && linesRoom?.textSize == textSize ? linesRoom?.height : nil, alignment: .top) } "
            + ".outcomeLines() .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading) .padding(.horizontal, theme.margin)",
        // #442: the page one container, and the card's priority in it.
        ".padding(.horizontal, theme.margin) .accessibilityElement(children: .contain) .padding(.top, theme.innerGap)",
        ".accessibilityLabel(Self.spoken(request, decoded)) .accessibilitySortPriority(Self.cardPriority) .outcomeLines(false)",
        "if let kind = keptPlaces { EvenHeights(spacing: theme.rowGap) { place(.allow, kind) place(.deny, kind) if cardStands { offered } } }",
        // AMENDED (#442, deliberate): measured with its own answer's glyph
        // (was: the biometric's).
        "ZStack { ForEach(Wording.allCases, id: \\.self) { wording in "
            + "RequestButtonFace(label: Label(Self.title(verdict, kind, wording), systemImage: Self.symbol(verdict)), isPressed: false, "
            + "emphasis: .ink) } } .hidden()",
        "in offer: Offer) -> String { title(verdict, kind, offer.again == verdict ? .again : .usual) }",
        "Self.places(for: status, biometry: biometry, key: key, readOnly: readOnly)",
        "Self.cardStands(input: inputHeight, screen: screenHeight)",
        "ScrollView { InputDrawing(input: decoded.command, muted: muted) .equatable() "
            + ".onGeometryChange(for: CGFloat.self) { $0.size.height } action: { inputHeight = $0 } } "
            + ".frame(height: Self.inputBoxHeight(input: inputHeight, screen: screenHeight)) .scrollBounceBehavior(.basedOnSize) "
            + "if Self.inputScrolls(input: inputHeight, screen: screenHeight) { CaptionLine(line: Self.longInput) }",
        // The drawing: a lazy stack (a 32 KB input's marks are thousands of
        // color runs; only the chunks in sight are built), redrawn only when
        // the input or its tone changes.
        "lhs.input == rhs.input && lhs.muted == rhs.muted",
        "let chunks = VisibleWhitespace.chunks(input) LazyVStack(alignment: .leading, spacing: 0) { "
            + "ForEach(chunks.indices, id: \\.self) { index in "
            + "Text(VisibleWhitespace.attributed(chunks[index], mark: theme.inkSecondary)) "
            + ".fixedSize(horizontal: false, vertical: true) .frame(maxWidth: .infinity, alignment: .leading) } } "
            + ".font(theme.bodyFont.monospaced()) .foregroundStyle(muted ? theme.inkSecondary : theme.ink)",
        ".onGeometryChange(for: CGFloat.self) { $0.size.height } action: { screenHeight = $0 }",
        ".themedCard(castsShadow: !muted) .accessibilityElement(children: .ignore) .accessibilityLabel(Self.spoken(request, decoded))",
        "inputBox(muted: muted) let options = Self.optionLines(decoded) if !options.isEmpty {",
        "let muted = Self.mutesCard(status)",
        ".padding(.leading, glyphColumn + theme.innerGap * 2) "
            + ".overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) { "
            + "Image(systemName: Self.toolSymbol(request.toolName))",
        ".foregroundStyle(muted ? theme.inkSecondary : theme.accent)",
        "let line = status.line(at: now, biometric: biometry.kind) if let symbol = Self.confirmationSymbol(status) {",
        "} else { CaptionLine(line: line) }",
        ".onChange(of: status) { old, new in guard let text = Self.announcement(from: old, to: new, at: now, key: key) else { return } "
            + "var spoken = AttributedString(text) spoken.accessibilitySpeechAnnouncementPriority = .high "
            + "AccessibilityNotification.Announcement(spoken).post() }",
        // AMENDED (#442, deliberate): each answer with its own glyph (was: the
        // biometric's on both).
        "Label(Self.title(.allow, kind, in: offer), systemImage: Self.symbol(.allow)) } .buttonStyle(RequestButtonStyle(emphasis: .accent))",
        "Label(Self.title(.deny, kind, in: offer), systemImage: Self.symbol(.deny)) } .buttonStyle(RequestButtonStyle(emphasis: .ink))",
        "guard case .available(let kind) = biometry else { return Offer(answers: nil, caption: answersUnavailable(biometry.kind)) }",
        footnoteShape,
    ]

    /// The state line with its reading priority, and the note's priority.
    static let stateRead = "                    stateLine\n"
        + "                        .accessibilitySortPriority(Self.readingPriority(status.line(at: now, biometric: biometry.kind)))\n"
    static let noteRead = "                            .accessibilitySortPriority(Self.readingPriority(note))\n"

    /// The room the lines after the answers keep, on their group.
    static let roomFrame = "                .frame(minHeight: keptPlaces != nil && linesRoom?.textSize == textSize ? linesRoom?.height : nil, alignment: .top)\n"

    static func compositionFailures(screen: String, buttonStyle: String) -> [String] {
        let code = SettingsReachabilityTests.flat(screen)
        var failures = compositionShapes.filter { !code.contains($0) }.map { "the screen lost '\($0)'" }
        if code.contains("Text(verbatim: request.inputPreview)")
            || CloudKitStructureTests.occurrences(of: "VisibleWhitespace.attributed(", in: code) != 1 {
            failures.append("the input must be drawn once, with its whitespace marked")
        }
        if CloudKitStructureTests.matchCount(#"\$linesRoom\b|\blinesRoom\s*=(?!=)"#, in: code) != 1 {
            failures.append("the room the lines keep must be written at one site")
        }
        if let box = CloudKitStructureTests.body(after: "@ViewBuilder private func inputBox(muted: Bool) -> some View {",
                                                 in: CloudKitStructureTests.codeOnly(screen)) {
            for token in ["Button(", "answers", "stateLine", "status.line", "footnote", "optionLines"] where box.contains(token) {
                failures.append("'\(token)' inside the input's box — it scrolls away with the input")
            }
        } else {
            failures.append("the input's box moved (the lock would be vacuous)")
        }
        let style = SettingsReachabilityTests.flat(buttonStyle)
        if !style.contains(".frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)")
            || style.range(of: #"minHeight:\s*[0-9]"#, options: .regularExpression) != nil {
            failures.append("the answers' height must come from the theme's touch target")
        }
        return failures
    }

    @Test func theScreenKeepsTheReviewedComposition() throws {
        let screen = try Self.code(Self.screenFile)
        let style = try Self.code(Self.buttonStyleFile)
        #expect(Self.compositionFailures(screen: screen, buttonStyle: style).isEmpty,
                "\(Self.compositionFailures(screen: screen, buttonStyle: style))")
        let mutants: [(String, String, String)] = [
            ("the input drawn bare", screen.replacingOccurrences(
                of: "Text(VisibleWhitespace.attributed(chunks[index], mark: theme.inkSecondary))",
                with: "Text(verbatim: request.inputPreview)"), style),
            ("the input as one text", screen.replacingOccurrences(
                of: "let chunks = VisibleWhitespace.chunks(input)",
                with: "let chunks = [VisibleWhitespace.segments(input)]"), style),
            ("every chunk built at once", screen.replacingOccurrences(
                of: "LazyVStack(alignment: .leading, spacing: 0)", with: "VStack(alignment: .leading, spacing: 0)"), style),
            ("the tone not compared", screen.replacingOccurrences(
                of: "lhs.input == rhs.input && lhs.muted == rhs.muted", with: "lhs.input == rhs.input"), style),
            ("redrawn on every pass", screen.replacingOccurrences(
                of: "InputDrawing(input: decoded.command, muted: muted)\n                .equatable()\n",
                with: "InputDrawing(input: decoded.command, muted: muted)\n"), style),
            // #334: the box draws the decoded command, and the lines under
            // it stand outside the box.
            ("the copy drawn in the box", screen.replacingOccurrences(
                of: "InputDrawing(input: decoded.command, muted: muted)", with: "InputDrawing(input: request.inputPreview, muted: muted)"),
             style),
            ("the option lines in the box", screen.replacingOccurrences(
                of: "        .scrollBounceBehavior(.basedOnSize)\n",
                with: "        .scrollBounceBehavior(.basedOnSize)\n        ForEach(Self.optionLines(decoded), id: \\.self) { Text(verbatim: $0) }\n"),
             style),
            ("the option lines dropped", screen.replacingOccurrences(
                of: "            let options = Self.optionLines(decoded)\n", with: "            let options: [String] = []\n"), style),
            ("the box uncapped", screen.replacingOccurrences(
                of: ".frame(height: Self.inputBoxHeight(input: inputHeight, screen: screenHeight))", with: ""), style),
            ("the answers in the box", screen.replacingOccurrences(
                of: "        .scrollBounceBehavior(.basedOnSize)\n",
                with: "        .scrollBounceBehavior(.basedOnSize)\n        answers\n"), style),
            // AMENDED (#422, deliberate): the state before the answers fails
            // now (was: the answers before the state).
            // AMENDED (#442, deliberate): this canary and the next cut again on
            // their lines, which carry a reading priority now (was: each line
            // alone).
            ("the state before the answers", screen.replacingOccurrences(of: Self.stateRead, with: "")
                .replacingOccurrences(of: "                promptCard\n                answers\n",
                                      with: "                promptCard\n                stateLine\n                answers\n"), style),
            ("the note before the answers", screen.replacingOccurrences(
                of: "                    if let note = status.note(key: key) {\n                        CaptionLine(line: note)\n" + Self.noteRead
                    + "                    }\n", with: "")
                .replacingOccurrences(of: "                promptCard\n                answers\n",
                                      with: "                promptCard\n                if let note = status.note(key: key) { CaptionLine(line: note) }\n                answers\n"),
             style),
            ("the kept room on the page's stack", screen.replacingOccurrences(of: Self.roomFrame, with: "")
                .replacingOccurrences(of: "            .padding(.horizontal, theme.margin)\n",
                                      with: Self.roomFrame + "            .padding(.horizontal, theme.margin)\n"), style),
            ("a second site that writes it", screen.replacingOccurrences(
                of: "        .onChange(of: status) { old, new in\n",
                with: "        .onChange(of: waiting) { linesRoom = nil }\n        .onChange(of: status) { old, new in\n"), style),
            ("the places not kept", screen.replacingOccurrences(of: "        if let kind = keptPlaces {", with: "        if let kind = offer.answers {"),
             style),
            ("the answers before the card has its height", screen.replacingOccurrences(of: "if cardStands { offered }", with: "offered"), style),
            ("the places read out", screen.replacingOccurrences(of: "        .hidden()\n", with: "        .opacity(0)\n"), style),
            ("a place measured by its usual words alone", screen.replacingOccurrences(of: "ForEach(Wording.allCases, id: \\.self) { wording in",
                                                                                      with: "ForEach([Wording.usual], id: \\.self) { wording in"), style),
            // AMENDED (#442, deliberate): cut again on the answer's own glyph
            // (was: on the biometric's).
            ("a longer title held to fewer lines", screen.replacingOccurrences(
                of: "Label(Self.title(.allow, kind, in: offer), systemImage: Self.symbol(.allow))\n",
                with: "Label(Self.title(.allow, kind, in: offer), systemImage: Self.symbol(.allow)).lineLimit(3)\n"), style),
            ("a title the place does not measure", screen.replacingOccurrences(
                of: "title(verdict, kind, offer.again == verdict ? .again : .usual)",
                with: "offer.again == verdict ? \"\\(againTitle(verdict, kind)), once more\" : title(verdict, kind, .usual)"), style),
            ("the glyph off the name's baseline", screen.replacingOccurrences(
                of: ".overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline))",
                with: ".overlay(alignment: .topLeading)"), style),
            ("the name drawn under the glyph", screen.replacingOccurrences(
                of: "            .padding(.leading, glyphColumn + theme.innerGap * 2)\n", with: ""), style),
            ("a finished card still raised", screen.replacingOccurrences(
                of: ".themedCard(castsShadow: !muted)", with: ".themedCard()"), style),
            ("the confirming line without the biometric", screen.replacingOccurrences(
                of: "let line = status.line(at: now, biometric: biometry.kind)", with: "let line = status.line(at: now)"), style),
            ("Sent as a plain caption", screen.replacingOccurrences(
                of: "if let symbol = Self.confirmationSymbol(status) {", with: "if let symbol = Optional<String>.none {"), style),
            ("Sent not announced", screen.replacingOccurrences(
                of: "AccessibilityNotification.Announcement(spoken).post()", with: ""), style),
            ("the unavailable line unnamed", screen.replacingOccurrences(
                of: "answersUnavailable(biometry.kind)) }", with: "answersUnavailable(nil)) }"), style),
            // AMENDED (#442, deliberate): Deny with Allow's glyph fails now
            // (was: Deny without the biometric's glyph).
            ("Deny with Allow's glyph", screen.replacingOccurrences(
                of: "Label(Self.title(.deny, kind, in: offer), systemImage: Self.symbol(.deny))",
                with: "Label(Self.title(.deny, kind, in: offer), systemImage: Self.symbol(.allow))"), style),
            ("a place measured with another glyph than its answer's", screen.replacingOccurrences(
                of: "Label(Self.title(verdict, kind, wording), systemImage: Self.symbol(verdict))",
                with: "Label(Self.title(verdict, kind, wording), systemImage: kind.symbol)"), style),
            // #442: what VoiceOver reads first.
            ("the priority left off the state line", screen.replacingOccurrences(of: Self.stateRead, with: "                    stateLine\n"), style),
            ("the priority left off the note", screen.replacingOccurrences(of: Self.noteRead, with: ""), style),
            ("the priority left off the reason", screen.replacingOccurrences(
                of: "                            .accessibilitySortPriority(Self.readingPriority(caption))\n", with: ""), style),
            ("the card read after the warnings", screen.replacingOccurrences(
                of: "        .accessibilitySortPriority(Self.cardPriority)\n", with: ""), style),
            ("the page no container", screen.replacingOccurrences(
                of: "            .accessibilityElement(children: .contain)\n", with: ""), style),
            // #154: an answer sent again says so.
            // AMENDED (#442, deliberate): cut again on the answer's own glyph
            // (was: on the biometric's).
            ("a resend titled as a fresh answer", screen.replacingOccurrences(
                of: "Label(Self.title(.allow, kind, in: offer), systemImage: Self.symbol(.allow))",
                with: "Label(Self.allowTitle(kind), systemImage: Self.symbol(.allow))"), style),
            // #154 design review: the footnote's words follow the state.
            ("the footnote says the dialog stays open in every state", screen.replacingOccurrences(
                of: "Text(Self.footnoteText(status))", with: "Text(Self.footnote)"), style),
            // #194 polish: a read-only prompt has no footnote.
            ("the footnote said while read only", screen.replacingOccurrences(
                of: "if Self.showsFootnote(status, readOnly: readOnly) {", with: "if Self.showsFootnote(status) {"), style),
            ("a hard-coded touch target", screen, style.replacingOccurrences(
                of: "minHeight: theme.minTouchTarget", with: "minHeight: 44")),
        ]
        for (name, mutantScreen, mutantStyle) in mutants {
            #expect(mutantScreen != screen || mutantStyle != style, "canary '\(name)' did not apply")
            #expect(!Self.compositionFailures(screen: mutantScreen, buttonStyle: mutantStyle).isEmpty,
                    "canary '\(name)' was NOT caught")
        }
    }

    /// The request sheet hangs off the main screen, before the palette is
    /// applied, so it is drawn in the owner's palette like Settings.
    /// AMENDED (#422, deliberate): it is what the root's one sheet shows for a
    /// prompt's value, and the launch's prompt comes through the root's one
    /// function (was: a sheet and a first value of its own).
    @Test func theRequestSheetIsDrawnInThePalette() throws {
        let root = SettingsReachabilityTests.flat(try SettingsReachabilityTests.rootCode())
        let sheetRange = try #require(root.range(of: SettingsReachabilityTests.sheet))
        #expect(root[sheetRange].contains("case .prompt(let id): PendingRequestSheet(inbox: inbox, id: id)"))
        #expect(CloudKitStructureTests.occurrences(of: "PendingRequestSheet(", in: root) == 1)
        let palette = try #require(root.range(of: SettingsReachabilityTests.palette))
        #expect(sheetRange.upperBound < palette.lowerBound)
        #expect(root.contains(SettingsReachabilityTests.launch))
    }
}

/// A decision writer that answers every write with `outcome` and runs
/// `during` as each write begins (on the main actor, where the inbox
/// lives), so a test can read the request while its save is under way.
/// Nothing is written anywhere.
@MainActor
final class PeekingDecisionWriter: DecisionWriter {
    private let outcome: DecisionWriteOutcome
    var during: (() -> Void)?

    init(_ outcome: DecisionWriteOutcome) {
        self.outcome = outcome
    }

    func write(_ decision: PhoneDecision) async -> DecisionWriteOutcome {
        during?()
        return outcome
    }
}

/// What a test notes down, from any thread.
final class Notes<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value] = []
    func note(_ value: Value) { lock.lock(); values.append(value); lock.unlock() }
    var all: [Value] { lock.lock(); defer { lock.unlock() }; return values }
}
