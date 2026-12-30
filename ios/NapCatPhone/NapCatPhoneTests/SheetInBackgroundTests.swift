import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The main screen's sheet as the app enters the background (#435): the main
/// screen itself, its scene phase scripted, one after the other with its other
/// live tests. A prompt's sheet closes, and a push tapped after that opens its
/// own prompt; Settings stays; a save under way goes on to its end as it does
/// with the sheet left open, and a match that arrives after it ends Unverified
/// (#445). Fakes only.
extension RootSheetTests {
    /// The match and the save of the answers, each waiting until the test says
    /// how it ends, with how often a match was asked for and what was written.
    @MainActor final class Answers: BiometricGate, DecisionWriter {
        let desk = PromptTitleTests.Desk()
        private(set) var asked = 0
        private(set) var written: [PhoneDecision] = []

        func availability() -> BiometricAvailability { desk.availability() }

        func confirm(reason: String) async -> BiometricResult {
            asked += 1
            return await desk.confirm(reason: reason)
        }

        func write(_ decision: PhoneDecision) async -> DecisionWriteOutcome {
            written.append(decision)
            return await desk.write(decision)
        }
    }

    // MARK: A prompt's sheet

    /// While the app is only inactive a prompt's sheet stays; as the app enters
    /// the background it closes, and nothing is read until the return; a push
    /// tapped after the return opens its own prompt.
    @Test func aPromptsSheetClosesAsTheAppEntersTheBackground() async throws {
        try await Accessible.on {
            let root = try Root()
            defer { root.close() }
            #expect(try await root.shows(nil))
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"))
            var reads: Int = root.source.calls.count
            root.phase.value = .inactive
            #expect(try await root.shows("1"), "inactive")
            #expect(root.source.calls.count == reads)
            root.phase.value = .active
            #expect(try await root.shows("1"), "active again")
            #expect(try await root.hasRead(reads + 1), "read once as the app is active again")
            root.phase.value = .inactive
            #expect(try await root.shows("1"), "inactive once more")
            root.entersBackground()
            let isGone: Bool = try await root.shows(nil)
            try #require(isGone, "in the background it is gone")
            #expect(root.source.calls.count == reads + 1, "nothing is read in the background")
            root.phase.value = .inactive
            #expect(try await root.shows(nil), "on the way back nothing opens")
            #expect(root.source.calls.count == reads + 1, "nothing is read before the return")
            root.phase.value = .active
            #expect(try await root.hasRead(reads + 2), "read once on the return")
            #expect(try await root.shows(nil), "nothing opens by itself")
            #expect(root.inbox.pendingRequests.count == 2)
            reads = root.source.calls.count
            try await root.tap(root.requests[1])
            #expect(try await root.shows("2"))
            #expect(root.source.calls.count == reads + 1, "the tap's own read")
        }
    }

    /// A push tapped in the background, in the first turn after the main screen
    /// has said that no sheet is up, opens its own prompt, and that sheet stays
    /// as the app comes back.
    @Test func aPushTappedInTheBackgroundOpensItsOwnPrompt() async throws {
        try await Accessible.on {
            let root = try Root()
            defer { root.close() }
            #expect(try await root.shows(nil))
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"))
            root.phase.value = .inactive
            #expect(try await root.shows("1"))
            let reads: Int = root.source.calls.count
            try await root.entersTheBackground()
            let before: String = root.standing
            try await root.tap(root.requests[1])
            #expect(try await root.shows("2"), "in the background: \(root.standing); before the push: \(before)")
            #expect(root.source.calls.count == reads + 1, "the tap's own read alone")
            root.phase.value = .inactive
            #expect(try await root.shows("2"), "on the way back: \(root.standing); before the push: \(before)")
            root.phase.value = .active
            #expect(try await root.shows("2"), "active again: \(root.standing); before the push: \(before)")
        }
    }

    // MARK: Settings

    /// Settings stays through the background and the return, and a push tapped
    /// meanwhile, or after, opens nothing: not then, nor once Settings closes.
    @Test func settingsStaysThroughTheBackground() async throws {
        try await Accessible.on {
            let root = try Root()
            defer { root.close() }
            #expect(try await root.shows(nil))
            try await root.press("Settings")
            #expect(try await root.shows("Settings"))
            root.phase.value = .inactive
            #expect(try await root.shows("Settings"), "inactive")
            root.entersBackground()
            let stays: Bool = try await root.shows("Settings")
            try #require(stays, "in the background it stays")
            try await root.tap(root.requests[0])
            #expect(try await root.shows("Settings"), "a push tapped in the background")
            for phase in [ScenePhase.inactive, .active] {
                root.phase.value = phase
                #expect(try await root.shows("Settings"), "\(phase) again")
            }
            try await root.tap(root.requests[1])
            #expect(try await root.shows("Settings"), "a push tapped after the return")
            #expect(root.inbox.pendingRequests.count == 2)
            try await root.press(SettingsScreen.done)
            #expect(try await root.shows(nil), "nothing opens once it has closed")
        }
    }

    // MARK: An answer under way

    /// How an Allow ends that is under way as the app enters the background,
    /// and one that iCloud left unconfirmed before.
    enum Ending: CaseIterable, Sendable { case notConfirmed, saved, notSaved, leftUnconfirmed, unconfirmedBefore }

    /// What one answer came to: the request's status before the app leaves, as
    /// it has left, as the answer has ended and at the last; what was written;
    /// and what its sheet says and offers then.
    struct Course: Equatable {
        struct Written: Equatable {
            let prompt: PromptID, verdict: ApprovalWire.Verdict, at: Date
        }

        var statuses: [RequestStatus?] = []
        var written: [Written] = []
        var title = ""
        var offered: [String] = []
    }

    /// One Allow to its end. With `leaves` the app enters the background while
    /// it is under way and comes back once it has ended; its sheet closes, the
    /// prompt is listed, and its push, tapped then, opens it again. Without, the
    /// sheet stays open. With `isGiven` the match of one that ends not confirmed
    /// is given all the same.
    func course(_ ending: Ending, leaves: Bool, at now: Date, isGiven: Bool = false) async throws -> Course {
        let answers = Answers()
        defer { answers.desk.close() }
        let root = try Root(at: now, answers: answers)
        defer { root.close() }
        var found = Course()
        let id: PromptID = root.requests[0].id
        func note() { found.statuses.append(root.inbox.status(of: id)) }

        #expect(try await root.shows(nil))
        try await root.tap(root.requests[0])
        #expect(try await root.shows("1"))
        // A refused activation does nothing, so Allow is activated until it is taken.
        let isAsked: Bool = try await Accessible.wait(root.live) {
            if answers.asked == 0 { _ = Accessible.buttons(root.live.window, AnswerPlacesTests.allowTitle).first?.accessibilityActivate() }
            return answers.asked > 0
        }
        try #require(isAsked && root.inbox.entries[id]?.answer == .confirming(.allow), "the match is asked for")
        if ending != .notConfirmed {
            answers.desk.matches(true)
            try await root.comes(to: .sending(.allow))
        }
        if ending == .unconfirmedBefore {
            answers.desk.saves(.unconfirmed)
            try await root.comes(to: .unconfirmed(.allow))
        }
        note()

        if leaves {
            root.phase.value = .inactive
            #expect(try await root.shows("1"), "\(ending): inactive")
            root.entersBackground()
            let isGone: Bool = try await root.shows(nil)
            try #require(isGone, "\(ending): in the background it is gone")
        }
        note()

        switch ending {
        case .notConfirmed:
            answers.desk.matches(isGiven)
            try await root.comes(to: .notConfirmed)
        case .saved:
            answers.desk.saves(.saved)
            try await root.comes(to: .sent(.allow))
        case .notSaved:
            answers.desk.saves(.failed)
            try await root.comes(to: .unsent(.allow))
        case .leftUnconfirmed:
            answers.desk.saves(.unconfirmed)
            try await root.comes(to: .unconfirmed(.allow))
        case .unconfirmedBefore: break
        }
        note()

        if leaves {
            #expect(try await root.shows(nil), "\(ending): its end opens nothing")
            root.phase.value = .inactive
            #expect(try await root.shows(nil), "\(ending): on the way back")
            root.phase.value = .active
            #expect(try await root.shows(nil), "\(ending): nothing opens by itself")
            #expect(root.inbox.pendingRequests.contains { $0.id == id })
            // The row of the one that was answered begins with its line (#437).
            let line: PhoneLine = try #require(root.inbox.answerLines(at: now).first { $0.id == id }).line
            let rows: [String] = ["\(line.spoken). Bash permission prompt, ", "Bash permission prompt, "]
            let areListed: Bool = try await Accessible.wait(root.live) {
                rows.allSatisfy { Accessible.buttons(root.live.window, $0).count == 1 }
            }
            #expect(areListed, "\(ending): both prompts are listed, each once: \(Accessible.words(root.live.window))")
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"), "\(ending): opened again")
        }
        note()

        let last: RequestStatus = try #require(root.inbox.status(of: id))
        let expected: String = PendingRequestScreen.titleLine(last, at: now, key: root.inbox.keyHealth, biometric: .faceID)?.spoken ?? PendingRequestScreen.title
        let said: Bool = try await Accessible.wait(root.live) { Accessible.headings(root.live.window).contains { $0.accessibilityLabel == expected } }
        #expect(said, "\(ending): the sheet's title reads '\(expected)'")
        found.title = expected
        let titles: Set<String> = [AnswerPlacesTests.allowTitle, AnswerPlacesTests.denyTitle, PendingRequestScreen.againTitle(.allow, .faceID),
                                   PendingRequestScreen.againTitle(.deny, .faceID)]
        found.offered = Accessible.buttons(root.live.window).compactMap(\.accessibilityLabel).filter { titles.contains($0) }
        found.written = answers.written.map { Course.Written(prompt: $0.promptID, verdict: $0.verdict, at: $0.decidedAt) }
        #expect(answers.asked == 1, "\(ending): no second match is asked for")
        return found
    }

    /// An Allow under way as the app enters the background, and one that iCloud
    /// left unconfirmed before: the sheet closes, whatever the answer's state;
    /// a save goes on to its end, with the statuses and the write of one
    /// whose sheet was left open; and the prompt, listed while its record
    /// stands, opens again as it stands.
    // AMENDED (#445, deliberate): a match that arrives once the app has entered
    // the background ends as one that was not given: Unverified, nothing written,
    // both answers on offer (was: every answer under way went on to its end).
    @Test(arguments: Ending.allCases) func aSaveUnderWayGoesOnToItsEndAndAMatchAfterTheBackgroundEndsUnverified(_ ending: Ending) async throws {
        try await Accessible.on {
            let now = Date()
            let left: Course = try await course(ending, leaves: true, at: now)
            let open: Course = try await course(ending, leaves: false, at: now)
            #expect(left == open, "\(ending): \(left), and \(open) with the sheet left open")
            #expect(left.written.count == (ending == .notConfirmed ? 0 : 1))
            if ending == .notConfirmed {
                let given: Course = try await course(ending, leaves: true, at: now, isGiven: true)
                #expect(given == open, "a match given after it: \(given), and \(open) with none given")
            }
            let both: [String] = [AnswerPlacesTests.allowTitle, AnswerPlacesTests.denyTitle]
            let offered: [String]
            switch ending {
            case .notConfirmed, .notSaved: offered = both
            case .saved: offered = []
            case .leftUnconfirmed, .unconfirmedBefore: offered = [PendingRequestScreen.againTitle(.allow, .faceID)]
            }
            #expect(left.offered == offered, "\(ending): \(left.offered)")
        }
    }

    // MARK: What the main screen says of an answer

    /// What closes the sheet of an answer under way.
    enum Closing: CaseIterable, Sendable { case theBackground, close }

    /// How the prompt stands once it is read as the app is active again.
    enum Standing: CaseIterable, Sendable { case waits, takenBack, windowClosed }

    /// The line, to the letter: while the prompt waits its sheet's own note,
    /// and once it has ended how it ended and what became of the answer.
    /// AMENDED (#442, deliberate): each with its own severity, an error's for an
    /// answer that was not saved (was: a warning's for every one).
    nonisolated static func line(_ ending: Ending, _ standing: Standing) -> PhoneLine? {
        let (note, became): (PhoneLine, PhoneLine)
        switch ending {
        case .notConfirmed: (note, became) = (AnswerLineTests.unverified, AnswerLineTests.notConfirmedThen)
        case .notSaved: (note, became) = (AnswerLineTests.unsent, AnswerLineTests.failedThen)
        case .leftUnconfirmed: (note, became) = (AnswerLineTests.maybeAllow, AnswerLineTests.mayAllow)
        case .saved, .unconfirmedBefore: return nil
        }
        switch standing {
        case .waits: return note
        case .takenBack: return PhoneLine(text: "Withdrawn — \(became.text)", severity: became.severity)
        case .windowClosed: return PhoneLine(text: "Expired — \(became.text)", severity: became.severity)
        }
    }

    /// One Allow whose sheet closes while it is under way, to its end and to
    /// the read as the app is active again: what the main screen then says.
    func whatIsSaid(_ ending: Ending, _ closing: Closing, _ standing: Standing) async throws {
        let what = "\(ending), \(closing), \(standing)"
        let line: PhoneLine = try #require(Self.line(ending, standing))
        let answers = Answers()
        defer { answers.desk.close() }
        let root = try Root(answers: answers, isTakenBack: standing == .takenBack)
        defer { root.close() }
        let (id, window): (PromptID, UIWindow) = (root.requests[0].id, root.live.window)

        #expect(try await root.shows(nil))
        for severity in [PhoneSeverity.warning, .error] {
            #expect(try await root.glyph(severity).isEmpty, "\(what): no \(severity) before an answer")
        }
        try await root.tap(root.requests[0])
        #expect(try await root.shows("1"))
        // A refused activation does nothing, so Allow is activated until it is taken.
        let isAsked: Bool = try await Accessible.wait(root.live) {
            if answers.asked == 0 { _ = Accessible.buttons(window, AnswerPlacesTests.allowTitle).first?.accessibilityActivate() }
            return answers.asked > 0
        }
        try #require(isAsked && root.inbox.entries[id]?.answer == .confirming(.allow), "\(what): the match is asked for")
        if ending != .notConfirmed {
            answers.desk.matches(true)
            try await root.comes(to: .sending(.allow))
        }

        switch closing {
        case .theBackground:
            root.phase.value = .inactive
            try await root.live.run()
            root.entersBackground()
        case .close: try await root.press(PendingRequestScreen.closeTitle)
        }
        let isGone: Bool = try await root.shows(nil)
        try #require(isGone, "\(what): the sheet has closed")
        switch ending {
        case .notConfirmed:
            answers.desk.matches(false)
            try await root.comes(to: .notConfirmed)
        case .leftUnconfirmed:
            answers.desk.saves(.unconfirmed)
            try await root.comes(to: .unconfirmed(.allow))
        default:
            answers.desk.saves(.failed)
            try await root.comes(to: .unsent(.allow))
        }

        if standing == .windowClosed { root.clock.advance(PendingRequest.timeToLive) }
        let reads: Int = root.source.calls.count
        root.phase.value = .inactive
        try await root.live.run()
        root.phase.value = .active
        #expect(try await root.hasRead(reads + 1), "\(what): read once as the app is active again")

        // VoiceOver hears the line first: in the waiting row's own words, or
        // in those of the line that is left once the prompt has ended.
        let waits: Bool = standing == .waits
        let begins: String = "\(line.spoken). \(waits ? "Bash permission prompt, " : "The prompt came ")"
        let isSaid: Bool = try await Accessible.wait(root.live) { Accessible.words(window).contains { $0.hasPrefix(begins) } }
        #expect(isSaid, "\(what): '\(begins)' in \(Accessible.words(window))")
        let words: [String] = Accessible.words(window)
        #expect(words.filter { $0.contains(line.text) }.count == 1, "\(what): said once: \(words)")
        let listed: [NSObject] = Accessible.buttons(window).filter { ($0.accessibilityLabel ?? "").contains("Bash permission prompt, ") }
        let count: Int = switch standing { case .waits: 2; case .takenBack: 1; case .windowClosed: 0 }
        #expect(listed.count == count && root.inbox.pendingRequests.count == count, "\(what): the prompts under Waiting: \(words)")
        #expect(root.inbox.pendingRequests.contains { $0.id == id } == waits, "\(what)")
        // AMENDED (#442, deliberate): by the line's own severity word, and below
        // by its own color (was: the warning's for every one).
        let severityWord: String = line.severity == .error ? "Error: " : "Warning: "
        let warned: [NSObject] = listed.filter { ($0.accessibilityLabel ?? "").hasPrefix(severityWord) }
        #expect(warned.count == (waits ? 1 : 0), "\(what): its own row alone: \(words)")
        if waits { #expect(root.inbox.status(of: id)?.note(key: root.inbox.keyHealth) == line, "\(what): what its sheet says") }

        // The line's glyph is drawn, under the prompt's card while it waits.
        let glyph: [CGFloat] = try await root.glyph(line.severity)
        let card: CGFloat = warned.first?.accessibilityFrame.maxY ?? 0
        #expect(glyph.count > 50 && glyph.allSatisfy { $0 >= card - 1 }, "\(what): \(glyph.count) pixels, from \(glyph.min() ?? 0), the card to \(card)")
        #expect(answers.asked == 1 && answers.written.count == (ending == .notConfirmed ? 0 : 1), "\(what): one match asked for, one write at most")
    }

    /// An Allow under way as its sheet closes, by the background or by Close,
    /// which then ends not confirmed, not saved or left unconfirmed. Once the
    /// app is active again the main screen says so, with the line's own glyph,
    /// and VoiceOver hears it first: under the prompt's card while it waits,
    /// and on a line of its own once the prompt was taken back or its window
    /// has closed.
    @Test(arguments: [Ending.notConfirmed, .notSaved, .leftUnconfirmed], Closing.allCases)
    func whatTheMainScreenSaysOfAnAnswerOnceItsSheetHasClosed(_ ending: Ending, _ closing: Closing) async throws {
        try await Accessible.on {
            for standing in Standing.allCases { try await whatIsSaid(ending, closing, standing) }
        }
    }
}

extension RootSheetTests.Root {
    /// Whether the prompts come to have been read `count` times, and no more.
    func hasRead(_ count: Int) async throws -> Bool {
        let came: Bool = try await Accessible.wait(live) { source.calls.count >= count }
        return came && source.calls.count == count
    }

    /// The first request's answer comes to be `answer`.
    func comes(to answer: RequestAnswer) async throws {
        let id: PromptID = requests[0].id
        let isThere: Bool = try await Accessible.wait(live) { inbox.entries[id]?.answer == answer }
        try #require(isThere, "\(answer), not \(String(describing: inbox.entries[id]?.answer))")
    }

    /// How far down the window, in points, each pixel of `severity`'s color
    /// stands.
    /// AMENDED (#442, deliberate): any severity's (was: the warning's alone).
    func glyph(_ severity: PhoneSeverity) async throws -> [CGFloat] {
        let color: UInt32 = PaletteLint.SRGB(ThemeID.fallback.theme.tint(for: severity), .light).hex
        let picture: Picture = try await live.picture()
        return (0..<picture.height).flatMap { y in
            [CGFloat](repeating: CGFloat(y) / live.scale, count: picture.count(color, x: 0..<picture.width, y: y))
        }
    }

    /// Whether a sheet is up, as the main screen last told the inbox.
    var isSaidToBeUp: Bool? { Mirror(reflecting: inbox).descendant("sheetIsUp") as? Bool }

    /// What stands now, for a failure to say: what the inbox was last told,
    /// the system's sheet and its state, and what it shows.
    var standing: String {
        let told: String = isSaidToBeUp.map { $0 ? "up" : "not up" } ?? "unknown"
        let sheet: UIViewController? = live.window.rootViewController?.presentedViewController
        let state: String = sheet.map { $0.isBeingPresented ? "opening" : $0.isBeingDismissed ? "closing" : "up" } ?? "none"
        return "the inbox was last told '\(told)', the system's sheet is '\(state)', it shows '\(up ?? "nothing")'"
    }

    /// The app enters the background: the inbox is told first (#445), as the app
    /// delegate tells it, and the scene phase moves after that.
    func entersBackground() {
        inbox.enteredBackground()
        phase.value = .background
    }

    /// The app enters the background, up to the first turn of the main run
    /// loop after the main screen has said that no sheet is up.
    func entersTheBackground() async throws {
        try #require(isSaidToBeUp == true)
        entersBackground()
        let limit: ContinuousClock.Instant = .now + .seconds(10)
        while isSaidToBeUp == true, ContinuousClock.now < limit {
            await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
        }
        try #require(isSaidToBeUp == false, "in the background no sheet is up")
    }
}
