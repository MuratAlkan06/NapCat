import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// What the main screen says of this phone's answer to a prompt (#437): the
/// line for every answer against every phase, over an inbox with scripted
/// answers, and where it is drawn, spoken and read. Fakes only.
@MainActor @Suite struct AnswerLineTests {
    typealias F = RequestFixtures

    nonisolated static let now = ReceiverScreenTests.ageStart
    nonisolated static let pending: RequestPhase = .pending(until: now.addingTimeInterval(240))
    nonisolated static let ends: [(phase: RequestPhase, word: String)] = [(.expired, "Expired"), (.withdrawn, "Withdrawn")]
    nonisolated static let landings: [ApprovalWire.Verdict?] = [nil, .allow, .deny]
    nonisolated static let kinds: [BiometryKind?] = BiometryKind.allCases + [nil]

    // MARK: The table

    /// AMENDED (#442, deliberate): an answer this iPhone could not sign or save
    /// is an error (was: a warning, as Unverified).
    nonisolated static let unverified = PhoneLine(text: "Unverified — your answer wasn't confirmed, so nothing was sent", severity: .warning)
    nonisolated static let unsigned = PhoneLine(text: "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; try again",
                                                severity: .error)
    /// AMENDED (#453, deliberate): what Unsigned says to do follows where the
    /// pairing stands (was: the sentence above for every state).
    nonisolated static let unsignedBy: [(key: PhoneKeyring.Health, line: PhoneLine)] = [
        (.paired, unsigned), (.enrollmentChanged, unsigned), (.unpaired(.neverPaired), unsignedPairAgain),
        (.unpaired(.enrollmentChanged), unsignedPairAgain), (.unpaired(.pairAgain), unsignedPairAgain), (.unpaired(.unreadable), unsignedOnTheMac),
    ]
    nonisolated static let unsignedPairAgain =
        PhoneLine(text: "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; pair again with your Mac", severity: .error)
    nonisolated static let unsignedOnTheMac =
        PhoneLine(text: "Unsigned — this iPhone couldn't sign your answer, so nothing was sent; answer on your Mac", severity: .error)
    nonisolated static let unsent = PhoneLine(text: "Unsent — couldn't save your answer to iCloud; try again", severity: .error)
    nonisolated static let maybeAllow = PhoneLine(text: "Unconfirmed — Allow may already have reached your Mac; only Allow can be sent again",
                                                  severity: .warning)
    nonisolated static let maybeDeny = PhoneLine(text: "Unconfirmed — Deny may already have reached your Mac; only Deny can be sent again",
                                                 severity: .warning)
    nonisolated static let answered = PhoneLine(text: "Answered — an answer to this prompt was already saved", severity: .info)

    nonisolated static func plain(_ text: String) -> PhoneLine { PhoneLine(text: text, severity: .nominal) }

    /// What is said of an answer once its prompt has ended, after the word that
    /// says how: one that was not sent has its note's severity.
    nonisolated static let notConfirmedThen = PhoneLine(text: "your answer was not sent", severity: .warning)
    nonisolated static let failedThen = PhoneLine(text: "your answer was not sent", severity: .error)
    nonisolated static let mayAllow = PhoneLine(text: "Allow may have reached your Mac", severity: .warning)
    nonisolated static let mayDeny = PhoneLine(text: "Deny may have reached your Mac", severity: .warning)

    /// Every answer: what is said while the prompt waits, and what of the
    /// answer once it has ended, each with no answer left unconfirmed before,
    /// with an Allow, and with a Deny.
    /// AMENDED (#442, deliberate): what is said of an ended prompt's answer
    /// carries its severity (was: its words alone, each a warning).
    nonisolated static let table: [(answer: RequestAnswer, waits: [PhoneLine?], ended: [PhoneLine?])] = [
        (.none, [nil, maybeAllow, maybeDeny], [nil, mayAllow, mayDeny]),
        (.confirming(.allow), Array(repeating: plain("Confirming — Allow, waiting for Face ID"), count: 3),
         [nil, mayAllow, mayDeny]),
        (.confirming(.deny), Array(repeating: plain("Confirming — Deny, waiting for Face ID"), count: 3),
         [nil, mayAllow, mayDeny]),
        (.sending(.allow), Array(repeating: plain("Sending — saving Allow to iCloud"), count: 3),
         [nil, mayAllow, mayDeny]),
        (.sending(.deny), Array(repeating: plain("Sending — saving Deny to iCloud"), count: 3),
         [nil, mayAllow, mayDeny]),
        (.sent(.allow), Array(repeating: plain("Sent — Allow is saved; your Mac hasn't confirmed it"), count: 3), [nil, nil, nil]),
        (.sent(.deny), Array(repeating: plain("Sent — Deny is saved; your Mac hasn't confirmed it"), count: 3), [nil, nil, nil]),
        (.answeredElsewhere, [answered, answered, answered], [nil, nil, nil]),
        (.notConfirmed, [unverified, maybeAllow, maybeDeny],
         [notConfirmedThen, mayAllow, mayDeny]),
        (.unsigned, [unsigned, maybeAllow, maybeDeny],
         [failedThen, mayAllow, mayDeny]),
        (.unsent(.allow), [unsent, maybeAllow, maybeDeny],
         [failedThen, mayAllow, mayDeny]),
        (.unsent(.deny), [unsent, maybeAllow, maybeDeny],
         [failedThen, mayAllow, mayDeny]),
        (.unconfirmed(.allow), [maybeAllow, maybeAllow, maybeDeny],
         [mayAllow, mayAllow, mayDeny]),
        (.unconfirmed(.deny), [maybeDeny, maybeAllow, maybeDeny],
         [mayDeny, mayAllow, mayDeny]),
    ]

    nonisolated static func line(_ phase: RequestPhase, _ answer: RequestAnswer, _ landed: ApprovalWire.Verdict?,
                                 _ kind: BiometryKind? = .faceID, key: PhoneKeyring.Health = .paired) -> PhoneLine? {
        AnswerLine.line(phase: phase, answer: answer, mayHaveLanded: landed, at: now, biometric: kind, key: key)
    }

    /// Every combination there is on a paired iPhone, with its line.
    nonisolated static let all: [(phase: RequestPhase, answer: RequestAnswer, landed: ApprovalWire.Verdict?, line: PhoneLine?)] =
        ([pending] + ends.map(\.phase)).flatMap { phase in
            table.flatMap { row in landings.map { (phase, row.answer, $0, line(phase, row.answer, $0)) } }
        }

    /// An answer that failed, on a prompt that has ended.
    nonisolated static func ended(_ request: PendingRequest, _ answer: RequestAnswer = .unsent(.allow), _ phase: RequestPhase = .expired) -> AnswerLine {
        AnswerLine(request: request, line: line(phase, answer, nil)!, hasEnded: true)
    }

    nonisolated static func waiting(_ request: PendingRequest, _ answer: RequestAnswer = .unsent(.allow)) -> AnswerLine {
        AnswerLine(request: request, line: line(pending, answer, nil)!, hasEnded: false)
    }

    /// AMENDED (#453, deliberate): and for each state of the pairing Unsigned's
    /// own words, every other line as on a paired iPhone (was: a paired one
    /// alone).
    @Test func everyAnswerAgainstEveryPhaseGivesItsLine() {
        #expect(Set(Self.unsignedBy.map { "\($0.key)" }) == Set(SettingsScreenTests.healths.map { "\($0)" }), "every state of the pairing")
        for (key, unsigned) in Self.unsignedBy {
            for row in Self.table {
                for (at, landed) in Self.landings.enumerated() {
                    let waits: PhoneLine? = row.waits[at] == Self.unsigned ? unsigned : row.waits[at]
                    #expect(Self.line(Self.pending, row.answer, landed, key: key) == waits, "\(key), \(row.answer), \(String(describing: landed))")
                    for (phase, _) in Self.ends {
                        #expect(Self.line(phase, row.answer, landed, key: key) == Self.line(phase, row.answer, landed), "\(key), \(phase), \(row.answer)")
                    }
                }
            }
        }
        for row in Self.table {
            for (at, landed) in Self.landings.enumerated() {
                let waits: PhoneLine? = Self.line(Self.pending, row.answer, landed)
                #expect(waits == row.waits[at], "waiting, \(row.answer), \(String(describing: landed))")
                for (phase, word) in Self.ends {
                    let want: PhoneLine? = row.ended[at].map { PhoneLine(text: "\(word) — \($0.text)", severity: $0.severity) }
                    #expect(Self.line(phase, row.answer, landed) == want, "\(word), \(row.answer), \(String(describing: landed))")
                }
            }
        }
        #expect(Self.all.count == 126)
        for line in Self.all.compactMap(\.line) {
            #expect(ListStateTests.captionRegisterFailures(line.text).isEmpty, "\(ListStateTests.captionRegisterFailures(line.text))")
        }
    }

    /// #442: an answer left Unverified, Unsigned or Unsent, with none left
    /// unconfirmed before it, has one severity: its note's while the prompt
    /// waits, and its line's once the prompt has ended. A match that was not
    /// given is a warning; an answer that was not signed or not saved an error.
    @Test func anEndedPromptsLineHasItsNotesSeverity() throws {
        let severities: [(answer: RequestAnswer, severity: PhoneSeverity)] = [
            (.notConfirmed, .warning), (.unsigned, .error), (.unsent(.allow), .error), (.unsent(.deny), .error)]
        for (answer, severity) in severities {
            let note: PhoneLine = try #require(Self.line(Self.pending, answer, nil))
            #expect(note.severity == severity, "\(answer)")
            for (phase, word) in Self.ends {
                #expect(Self.line(phase, answer, nil) == PhoneLine(text: "\(word) — your answer was not sent", severity: severity), "\(answer)")
                for landed in ApprovalWire.Verdict.allCases {
                    #expect(Self.line(phase, answer, landed)?.severity == .warning, "\(answer): one that may have reached the Mac stands over it")
                }
            }
        }
    }

    /// Wherever an answer may have reached the Mac, in every phase and after
    /// any later try, no line says or implies that nothing was sent; once the
    /// prompt has ended the line says that it may have, unless an answer is
    /// saved.
    @Test func anAnswerThatMayHaveReachedTheMacIsNeverSaidToBeUnsent() {
        let failed: [String] = ["not sent", "nothing was sent", "Unsent", "Unverified", "Unsigned"]
        var swept = 0
        for (phase, answer, landed, line) in Self.all {
            var isUnconfirmed: Bool = landed != nil
            if case .unconfirmed = answer { isUnconfirmed = true }
            guard isUnconfirmed else { continue }
            swept += 1
            let text: String = line?.text ?? ""
            #expect(failed.allSatisfy { !text.contains($0) }, "\(phase) \(answer) \(String(describing: landed)): \(text)")
            guard !phase.isPending else { continue }
            var isSaved: Bool = answer == .answeredElsewhere
            if case .sent = answer { isSaved = true }
            #expect(text.contains("may have reached your Mac") == !isSaved, "\(phase) \(answer) \(String(describing: landed)): \(text)")
        }
        #expect(swept == 3 * (2 * Self.table.count + 2))
        for word in failed { #expect(Self.all.contains { $0.line?.text.contains(word) == true }, "vacuity: \(word)") }
    }

    @Test func theLinesNameAnAnswerNeverItsEffect() {
        for text in Self.all.compactMap(\.line?.text) {
            #expect(!text.contains("Allowed") && !text.contains("Denied"), "\(text)")
        }
    }

    // MARK: A waiting prompt says what its sheet says

    /// What a prompt's sheet says of the answer: the note, or else the state
    /// line, unless the prompt only waits.
    /// AMENDED (#453, deliberate): the note for where the pairing stands (was:
    /// one note for every state).
    nonisolated static func sheetSays(_ status: RequestStatus, at now: Date, _ kind: BiometryKind?, _ key: PhoneKeyring.Health) -> PhoneLine? {
        if case .pending(_, nil) = status { return nil }
        return status.note(key: key) ?? status.line(at: now, biometric: kind)
    }

    @Test func aWaitingPromptsLineIsItsSheetsOwn() {
        for (phase, answer, landed, _) in Self.all where phase.isPending {
            let status = RequestStatus(phase: phase, answer: answer, mayHaveLanded: landed)
            for kind in Self.kinds {
                for key in SettingsScreenTests.healths {
                    let says: PhoneLine? = Self.sheetSays(status, at: Self.now, kind, key)
                    #expect(Self.line(phase, answer, landed, kind, key: key) == says, "\(answer) \(String(describing: landed)) \(key)")
                }
            }
        }
        #expect(Self.line(Self.pending, .none, nil) == nil, "a prompt that only waits")
    }

    /// A decision writer with a scripted outcome, that lets a test look while
    /// the save is under way.
    @MainActor final class Writer: DecisionWriter {
        var outcome: DecisionWriteOutcome = .saved
        var during: () -> Void = {}

        func write(_ decision: PhoneDecision) async -> DecisionWriteOutcome {
            during()
            return outcome
        }
    }

    /// An inbox holding one prompt, on a clock, a match and a writer a test
    /// sets.
    @MainActor struct World {
        let clock = TestClock()
        let gate = ScriptedBiometricGate()
        let writer = Writer()
        let keys = PhoneKeyringTests.World()
        let inbox: RequestInbox
        let request: PendingRequest

        init(_ kind: BiometryKind = .faceID) throws {
            gate.available = .available(kind)
            _ = try keys.pair()
            inbox = RequestInbox(writer: writer, biometrics: gate, keyring: keys.keyring, clock: { [clock] in clock.now })
            request = F.request(1, createdAt: clock.now)
            inbox.receive([request])
        }

        var lines: [AnswerLine] { inbox.answerLines(at: clock.now) }

        /// Allow, with the writer's outcome set first.
        func answer(_ outcome: DecisionWriteOutcome) async {
            writer.outcome = outcome
            await inbox.allow(request.id)
        }

        func closeTheWindow() { clock.advance(PendingRequest.timeToLive) }
    }

    /// Over the inbox, before an answer, while one is under way, and once it
    /// is left Unverified, Unsigned, Unsent or Unconfirmed, is saved, or was
    /// there already: the line is what its sheet says of it, with the
    /// biometric this phone has.
    @Test(arguments: [BiometryKind.faceID, .touchID]) func overTheInboxTheLineIsTheSheets(_ kind: BiometryKind) async throws {
        var said: [String] = []
        func look(_ world: World) {
            let (now, id): (Date, PromptID) = (world.clock.now, world.request.id)
            let want: PhoneLine? = world.inbox.status(of: id, at: now).flatMap {
                Self.sheetSays($0, at: now, world.inbox.biometry.kind, world.inbox.keyHealth)
            }
            #expect(world.lines == (want.map { [AnswerLine(request: world.request, line: $0, hasEnded: false)] } ?? []))
            said.append(world.lines.first?.line.text ?? "")
        }
        func watched() throws -> World {
            let world = try World(kind)
            world.gate.during = { look(world) }
            world.writer.during = { look(world) }
            look(world)
            return world
        }
        let refused = try watched()
        refused.gate.confirms = false
        await refused.answer(.saved)
        look(refused)
        let mute = try watched()
        mute.keys.enclave.forced = .notAuthorized
        await mute.answer(.saved)
        look(mute)
        for outcomes: [DecisionWriteOutcome] in [[.saved], [.alreadyAnswered], [.failed], [.unconfirmed, .failed]] {
            let world = try watched()
            for outcome in outcomes {
                await world.answer(outcome)
                look(world)
            }
        }
        let (match, saving) = ("Confirming — Allow, waiting for \(kind.name)", "Sending — saving Allow to iCloud")
        #expect(said == ["", match, Self.unverified.text, "", match, Self.unsigned.text,
                         "", match, saving, "Sent — Allow is saved; your Mac hasn't confirmed it", "", match, saving, Self.answered.text,
                         "", match, saving, Self.unsent.text, "", match, saving, Self.maybeAllow.text, match, saving, Self.maybeAllow.text])
    }

    // MARK: A prompt that has ended

    /// Its window closed or its record gone, the prompt keeps the line of an
    /// answer left Unsent or Unconfirmed, is no longer pending, and is not
    /// again when its record is read again.
    /// AMENDED (#442, deliberate): the line of one that was not saved is an
    /// error (was: a warning, as one that may have reached the Mac still is).
    @Test(arguments: [false, true]) func aPromptThatHasEndedKeepsItsWarning(_ isWithdrawn: Bool) async throws {
        let word: String = isWithdrawn ? "Withdrawn" : "Expired"
        let cases: [(outcomes: [DecisionWriteOutcome], says: PhoneLine?)] = [
            ([], nil), ([.failed], Self.failedThen), ([.unconfirmed], Self.mayAllow),
            ([.unconfirmed, .failed], Self.mayAllow), ([.saved], nil), ([.alreadyAnswered], nil),
        ]
        for (outcomes, says) in cases {
            let world = try World()
            for outcome in outcomes { await world.answer(outcome) }
            #expect(world.inbox.pendingRequests == [world.request])
            #expect(world.lines.allSatisfy { !$0.hasEnded }, "\(outcomes): it still waits")
            if isWithdrawn { world.inbox.receive([]) } else { world.closeTheWindow() }
            let want: [AnswerLine] = says.map {
                [AnswerLine(request: world.request, line: PhoneLine(text: "\(word) — \($0.text)", severity: $0.severity), hasEnded: true)]
            } ?? []
            #expect(world.lines == want, "\(outcomes)")
            #expect(world.inbox.pendingRequests.isEmpty, "\(outcomes)")
            world.inbox.receive([world.request])
            #expect(world.lines == want && world.inbox.pendingRequests.isEmpty, "\(outcomes): read again")
        }
    }

    /// The window closes while an answer is being saved: nothing is said of a
    /// first one until that is done; one sent again may have reached the Mac
    /// already, and the line says so meanwhile.
    @Test func aWindowThatClosesWhileAnAnswerIsUnderWay() async throws {
        let first = try World()
        first.writer.during = {
            first.closeTheWindow()
            #expect(first.lines.isEmpty, "under way")
        }
        await first.answer(.failed)
        #expect(first.lines.map(\.line.text) == ["Expired — your answer was not sent"])
        let again = try World()
        await again.answer(.unconfirmed)
        again.writer.during = {
            again.closeTheWindow()
            #expect(again.lines.map(\.line.text) == ["Expired — Allow may have reached your Mac"])
        }
        await again.answer(.failed)
        #expect(again.lines.map(\.line.text) == ["Expired — Allow may have reached your Mac"])
    }

    /// Newest first, and nothing of any prompt once the switch is off.
    @Test func theLinesAreNewestFirstAndGoWithTheSwitch() async throws {
        let clock = TestClock()
        let requests: [PendingRequest] = [1, 2, 3].map { F.request($0, createdAt: clock.now.addingTimeInterval(Double($0) * 10 - 60)) }
        let writer = Writer()
        writer.outcome = .failed
        let inbox = PromptSyncTests.inbox(clock, ScriptedPromptSource(snapshots: [requests, [requests[2]]]), writer: writer)
        await inbox.syncPrompts(switchedOn: true)
        #expect(inbox.answerLines(at: clock.now).isEmpty)
        for request in requests { await inbox.deny(request.id) }
        #expect(inbox.answerLines(at: clock.now).map(\.id) == requests.reversed().map(\.id))
        await inbox.syncPrompts(switchedOn: true)
        #expect(inbox.answerLines(at: clock.now).map(\.hasEnded) == [false, true, true])
        await inbox.syncPrompts(switchedOn: false)
        #expect(inbox.answerLines(at: clock.now).isEmpty)
    }

    // MARK: The screen's own two

    /// A waiting prompt has its own line and no other's; a prompt that has
    /// ended has a row only once it is not among the waiting ones.
    @Test func eachLineStandsWithItsOwnPrompt() {
        let (first, second, third) = (F.request(1, createdAt: Self.now), F.request(2, createdAt: Self.now), F.request(3, createdAt: Self.now))
        let lines: [AnswerLine] = [Self.ended(third, .notConfirmed), Self.waiting(second), Self.ended(first)]
        #expect(ReceiverScreen.line(for: second, in: lines) == Self.unsent)
        #expect(ReceiverScreen.line(for: first, in: lines) == nil, "read as ended")
        #expect(ReceiverScreen.line(for: F.request(4, createdAt: Self.now), in: lines) == nil)
        #expect(ReceiverScreen.ended(lines, beside: [second]) == [lines[0], lines[2]])
        #expect(ReceiverScreen.ended(lines, beside: [second, first]) == [lines[0]], "it is still among the waiting ones")
        #expect(ReceiverScreen.ended(lines, beside: [first, second, third]).isEmpty)
        #expect(ReceiverScreen.ended([], beside: [first]).isEmpty)
    }

    // MARK: The words spoken

    /// AMENDED (#442, deliberate): each line begins with its own severity's
    /// word, an error's for an answer that was not saved, and Unverified's is
    /// asserted beside it (was: "Warning" before each).
    @Test func voiceOverHearsTheLineBeforeTheRow() {
        let bash: PendingRequest = ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 2)
        let row: String = ReceiverScreen.spoken(bash, at: Self.now)
        #expect(ReceiverScreen.spoken(bash, line: nil, at: Self.now) == row)
        #expect(ReceiverScreen.spoken(bash, line: Self.unsent, at: Self.now)
                == "Error: Unsent — couldn't save your answer to iCloud; try again. \(row)")
        #expect(ReceiverScreen.spoken(bash, line: Self.unverified, at: Self.now)
                == "Warning: Unverified — your answer wasn't confirmed, so nothing was sent. \(row)")
        #expect(ReceiverScreen.spoken(bash, line: Self.plain("Sending — saving Allow to iCloud"), at: Self.now)
                == "Sending — saving Allow to iCloud. \(row)")
        #expect(ReceiverScreen.spoken(bash, line: Self.answered, at: Self.now)
                == "Note: Answered — an answer to this prompt was already saved. \(row)")
        let unnamed: PendingRequest = ReceiverScreenTests.waiting("Read", project: "", minutesAgo: 2)
        #expect(ReceiverScreen.spoken(unnamed, line: Self.unsent, at: Self.now) == "\(Self.unsent.spoken). \(ReceiverScreen.spoken(unnamed, at: Self.now))")
        let old: PendingRequest = ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 12)
        let full: String = ReceiverScreen.age(of: old, at: Self.now, style: .full)
        #expect(EndedPromptRow.spoken(Self.ended(old), at: Self.now) == "Error: Expired — your answer was not sent. The prompt came \(full)")
        #expect(EndedPromptRow.spoken(Self.ended(old, .notConfirmed), at: Self.now)
                == "Warning: Expired — your answer was not sent. The prompt came \(full)")
        #expect(EndedPromptRow.came(old, at: Self.now, style: .short) == "The prompt came \(ReceiverScreen.age(of: old, at: Self.now, style: .short))")
        if Locale.current.language.languageCode == .english {
            #expect(row == "Bash permission prompt, project napcat, 2 minutes ago")
            #expect(EndedPromptRow.spoken(Self.ended(old), at: Self.now) == "Error: Expired — your answer was not sent. The prompt came 12 minutes ago")
        }
    }

    // MARK: Drawn whole

    /// The longest lines there are, under a card and on an ended prompt's row.
    nonisolated static func longest(_ hasEnded: Bool) -> PhoneLine {
        all.filter { $0.phase.isPending != hasEnded }.compactMap(\.line).max { $0.text.count < $1.text.count }!
    }

    /// On the main screen itself at the narrow width, at every text size, each
    /// is drawn whole: every character, no word broken, inside its place.
    @Test(arguments: DynamicTypeSize.allCases) func theLinesAreDrawnWhole(_ text: DynamicTypeSize) async throws {
        let theme: Theme = ThemeID.fallback.theme
        let created: Date = .now.addingTimeInterval(-120)
        let (one, two) = (F.request(1, createdAt: created), F.request(2, createdAt: created))
        let (note, warning): (PhoneLine, PhoneLine) = (Self.longest(false), Self.longest(true))
        let screen = ReceiverScreen(alerts: [], connection: .connected, fetch: .fetched, requests: [one], answerLines: [
            AnswerLine(request: one, line: note, hasEnded: false), AnswerLine(request: two, line: warning, hasEnded: true)])
        let texts: [TextProbe.Drawn] = try await TextProbe.live(screen, size: CGSize(width: 375, height: 3000), text: text)
        let came: String = EndedPromptRow.came(two, at: .now, style: .short)
        for (string, inset) in [(note.text, theme.margin), (warning.text, theme.margin + theme.rowPadding), (came, theme.margin + theme.rowPadding)] {
            let last: Int = string.utf16.count - 1
            let drawn: [TextProbe.Drawn] = texts.filter { $0.lines.flatMap { $0 }.max() == last && $0.frame.minX >= inset - 1 && $0.frame.maxX <= 375 - inset + 1 }
            let whole: [TextProbe.Drawn] = drawn.filter { text in
                let there: Set<Int> = Set(text.lines.flatMap { $0 })
                return string.utf16.enumerated().allSatisfy { $0.element == 0x20 || there.contains($0.offset) } && text.broken(in: string).isEmpty
            }
            #expect(!whole.isEmpty, "'\(string)': \(drawn.map { $0.broken(in: string) }), \(texts.map(\.frame))")
        }
    }

    // MARK: In the tree

    /// The main screen itself, with a waiting prompt whose answer was not
    /// saved and one that has ended: VoiceOver hears both, in their places,
    /// and has no more buttons than before; and each line's glyph is drawn.
    /// AMENDED (#442, deliberate): each in its own severity's color, an error's
    /// for an answer that was not saved, and a warning's for one that was not
    /// confirmed, asserted beside it (was: a warning's for each).
    @Test(arguments: [RequestAnswer.unsent(.allow), .notConfirmed]) func theLinesStandInTheirPlaces(_ answer: RequestAnswer) async throws {
        let theme: Theme = ThemeID.fallback.theme
        let created: Date = .now.addingTimeInterval(-120)
        let (one, two) = (F.request(1, createdAt: created), F.request(2, createdAt: created))
        func screen(_ lines: [AnswerLine]) -> ReceiverScreen {
            ReceiverScreen(alerts: [], connection: .connected, fetch: .fetched, requests: [one], answerLines: lines, replies: 2)
        }
        let (waiting, ended) = (Self.waiting(one, answer), Self.ended(two, answer))
        #expect(waiting.line.severity == ended.line.severity && ended.line.severity == (answer == .notConfirmed ? .warning : .error))
        let color: UInt32 = PaletteLint.SRGB(theme.tint(for: ended.line.severity), .light).hex
        func tinted(_ lines: [AnswerLine]) async throws -> Int {
            let live = try LiveView(screen(lines), size: CGSize(width: 375, height: 900))
            defer { live.close() }
            let picture = try await live.picture()
            return (0..<picture.height).reduce(0) { $0 + picture.count(color, x: 0..<picture.width, y: $1) }
        }
        let (none, first, both) = (try await tinted([]), try await tinted([waiting]), try await tinted([waiting, ended]))
        #expect(none == 0 && first > 50 && both > first + 50, "the glyphs: \(none), \(first), \(both)")
        try await Accessible.on {
            let live = try LiveView(screen([waiting, ended]), size: CGSize(width: 375, height: 900))
            defer { live.close() }
            let row: String = "\(waiting.line.spoken). Bash permission prompt, project napcat, "
            let warned: String = "\(ended.line.spoken). The prompt came "
            #expect(try await Accessible.wait(live) { Accessible.words(live.window).contains { $0.hasPrefix(warned) } }, "\(Accessible.words(live.window))")
            let words: [String] = Accessible.words(live.window)
            let places: [Int?] = [words.firstIndex { $0.hasPrefix(row) }, words.firstIndex { $0.hasPrefix(warned) },
                                  words.firstIndex(of: ReceiverScreen.repliesLine(2))]
            #expect(places.allSatisfy { $0 != nil } && places.compactMap { $0 } == places.compactMap { $0 }.sorted(), "\(words)")
            #expect(words.filter { $0.contains(waiting.line.text) }.count == 1 && words.filter { $0.contains(ended.line.text) }.count == 1, "each once: \(words)")
            let buttons: [String] = Accessible.buttons(live.window).compactMap(\.accessibilityLabel)
            #expect(buttons.count == 3 && buttons.contains { $0.hasPrefix(row) } && !buttons.contains { $0.hasPrefix(warned) }, "\(buttons)")
        }
    }

    // MARK: The source

    typealias Source = CloudKitStructureTests.Source
    static let modelFile = "\(CloudKitStructureTests.appDir)/Model/AnswerLine.swift"
    static let rowFile = "\(CloudKitStructureTests.appDir)/Screen/EndedPromptRow.swift"
    static let screenFile = ListStateTests.screenFile

    /// What the file that reads the lines names nowhere: a call of the inbox
    /// that answers, reads, opens or marks a prompt, a task, a timer, a store.
    static let banned: [String] = [
        #"\b(?:allow|deny|open|opened|receive|withdraw|tick|syncPrompts|refreshPrompts|sheetIs|refreshBiometry|refreshKeyHealth)\b"#,
        PushWiringTests.timerWords, #"\bTask\b"#, #"\b(?:UserDefaults|AppStorage|FileManager|Keychain\w*|SwiftData|CoreData)\b"#,
    ]
    static let entrySites: [String: [String: Int]] = [
        "Model/AnswerLine.swift": ["guard let entry = entries[request.id], let phase = phase(of: request.id, at: now),": 1],
    ]
    static let readSites: [String: [String: Int]] = [
        "Model/AnswerLine.swift": ["func answerLines(at now: Date) -> [AnswerLine] {": 1],
        "NapCatPhoneApp.swift": ["answerLines: inbox.answerLines(at: .now),": 1],
    ]
    static let buttons: [String: [String: Int]] = [
        "Screen/ReceiverScreen.swift": ["Button { open(request) } label: { WaitingCard(request: request, now: context.date) }": 1,
                                        "Button { openReplies() } label: {": 1],
    ]

    static func failures(_ app: [Source]) -> [String] {
        let model: [Source] = app.filter { $0.path == modelFile }
        let screens: [Source] = app.filter { [screenFile, rowFile].contains($0.path) }
        guard model.count == 1, screens.count == 2 else { return ["a file moved (the lock would be vacuous)"] }
        let code: String = ReplyStructureTests.code(model)[0].text
        var failures: [String] = banned.filter { CloudKitStructureTests.hits($0, in: code) }.map { "'\($0)' in \(modelFile)" }
        failures += ReplyStructureTests.sites(#"\bentries\b"#, entrySites, model, rule: "an entry is read at one line")
        failures += ReplyStructureTests.sites(#"(?:\.|\bfunc)\s*answerLines\b"#, readSites, app, rule: "the root alone asks for the lines")
        failures += ReplyStructureTests.sites(PromptTitleTests.controls, buttons, screens, rule: "no control comes with the lines")
        for (path, text) in ReplyStructureTests.code(screens) {
            if CloudKitStructureTests.hits(#"(?i)inbox"#, in: text) { failures.append("\(path) names the inbox") }
            if CloudKitStructureTests.hits(#"\b(?:AccessibilityNotification|UIAccessibility|sensoryFeedback|outcomeFeel)\b"#, in: text) {
                failures.append("\(path) announces a line, or makes one felt")
            }
        }
        let row: String = ReplyStructureTests.code(screens.filter { $0.path == rowFile })[0].text
        if CloudKitStructureTests.hits(#"\b(?:toolName|projectLabel|inputPreview)\b"#, in: row) { failures.append("an ended prompt's row names what it was for") }
        return failures
    }

    /// The lines are read at one place, and what reads them asks for no
    /// answer, reads no prompt and writes nothing; no control comes with them.
    @Test func theLinesAreReadAndNothingElse() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.failures(app).isEmpty, "\(Self.failures(app))")
        func add(_ path: String, _ text: String) -> [Source] { ReplyStructureTests.mutate(app, path) { $0 + "\n\(text)\n" } }
        func change(_ path: String, _ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, path) { $0.replacingOccurrences(of: old, with: new) }
        }
        ReplyStructureTests.checkCanaries([
            ("an answer asked for where the lines are read", add(Self.modelFile, "extension RequestInbox { func spare(_ id: PromptID) async { await allow(id) } }")),
            ("an entry written there", add(Self.modelFile, "extension RequestInbox { func spare(_ id: PromptID) { entries[id]?.withdrawn = true } }")),
            ("a second place that asks for the lines", add("\(CloudKitStructureTests.appDir)/Screen/PendingRequestSheet.swift",
                                                           "@MainActor func spare(inbox: RequestInbox) -> Int { inbox.answerLines(at: .now).count }")),
            ("a button on an ended prompt's row", change(Self.rowFile, "            CaptionLine(line: answer.line)\n",
                                                         "            Button(\"Clear\") {}\n            CaptionLine(line: answer.line)\n")),
            ("a timer where the lines are read", add(Self.modelFile, "let spare = Timer.publish(every: 1, on: .main, in: .common)")),
            ("a prompt marked where the lines are read", add(Self.modelFile, "extension RequestInbox { func spare() { tick() } }")),
            ("a touch on an ended prompt's row", change(Self.screenFile, "EndedPromptRow(answer: answer, now: context.date).themedCard(castsShadow: false)",
                                                        "EndedPromptRow(answer: answer, now: context.date).themedCard(castsShadow: false).onTapGesture {}")),
            ("the inbox handed to the screen", change(Self.screenFile, "    var answerLines: [AnswerLine] = []\n",
                                                      "    var answerLines: [AnswerLine] = []\n    var inbox: RequestInbox?\n")),
            ("the project on an ended prompt's row", change(Self.rowFile, "Text(verbatim: Self.came(", "Text(verbatim: answer.request.projectLabel + Self.came(")),
        ], app, Self.failures)
    }
}
