import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The Mac's sentences on the phone: the glyph each opening gives, held to
/// the Mac's source text, and where a drawn line may break. The words, and
/// what VoiceOver reads, are the Mac's.
@Suite struct AlertSentenceTests {
    typealias Subject = AlertSentence.Subject

    /// The Mac's sentences that name a project, as its own tests spell them:
    /// each kind with and without its minutes, prompts and counts.
    static let named: [(body: String, subject: Subject)] = [
        ("A Claude session finished in “garden” after 42 min — none still working on this Mac", .finished),
        ("A Claude session finished in “garden” after 42 min — 1 still working on this Mac", .finished),
        ("A Claude session finished in “garden” — none still working on this Mac", .finished),
        ("A Claude session finished in “garden” — 3 still working on this Mac", .finished),
        ("2 Claude sessions finished in “garden” — none still working on this Mac", .finished),
        ("2 Claude sessions finished in “garden” — 1 still working on this Mac", .finished),
        ("12 Claude sessions finished in “garden” — 3 still working on this Mac", .finished),
        ("Claude is waiting for you in “garden”", .waiting),
        ("Claude is waiting for you in “garden” — 12 min in", .waiting),
        ("Claude is waiting for you in “garden” — 12 min in — 1 other still working on this Mac", .waiting),
        ("Claude is waiting for you in “garden” — 3 others still working on this Mac", .waiting),
        ("Claude is waiting for you in “garden” — 12 min in — 1 Bash permission prompt", .waiting),
        ("Claude is waiting for you in “garden” — 12 min in — 3 permission prompts — 1 other still working on this Mac", .waiting),
        ("Claude is asking you a question in “garden”", .asking),
        ("Claude is asking you a question in “garden” — 3 min in", .asking),
        ("Claude is asking you a question in “garden” — 3 min in — 1 Bash permission prompt — 1 other still working on this Mac", .asking),
    ]

    /// Names with a space, hyphens, underscores, a digit after a hyphen and
    /// after an underscore, and one that reads like the sentence around it.
    static let names = ["my garden", "ab-compatibility-system", "claude_code_helpers", "release-2026", "notes_2026 (old)", "2 min in"]

    /// Every shape of sentence the Mac sends, with short and long counts.
    /// AMENDED (#426, deliberate): the named ones join (was: the ones that
    /// name no project alone).
    static let bodies: [(body: String, subject: Subject)] = {
        let kinds: [Int] = [1, 9, 15, 0, 12, 8]
        let others: [(body: String, subject: Subject)] = zip(names, kinds).map { (name: String, kind: Int) in
            (named[kind].body.replacingOccurrences(of: "garden", with: name), named[kind].subject)
        }
        return unnamed + named + others
    }()

    static let unnamed: [(body: String, subject: Subject)] = [
        ("A Claude session finished — none still working", .finished),
        ("A Claude session finished after 23 min — 1 still working", .finished),
        ("A Claude session finished after 1117 min — 12 still working", .finished),
        ("3 Claude sessions finished — 1 still working", .finished),
        ("12 Claude sessions finished — none still working", .finished),
        ("Claude is waiting for you", .waiting),
        ("Claude is waiting for you — 12 min in — 1 other still working", .waiting),
        ("Claude is waiting for you — 117 min in — 12 NotebookEdit permission prompts — 12 others still working", .waiting),
        ("Claude is waiting for you — 12 permission prompts", .waiting),
        ("Claude is asking you a question", .asking),
        ("Claude is asking you a question — 4 min in — 3 others still working", .asking),
        ("Connection was down 14 min.", .reconnected),
        ("Connection was down 614 min. 12 session alerts delivered late. 1 session alert dropped. 12 lid alerts missed.", .reconnected),
        ("Test message (17:35). ntfy push works — this is how the lid-close and session alerts will reach you.", .message),
        ("This Mac started going to sleep at 17:36 while 12 Claude Code tasks were still running, and Stay Awake is off.", .message),
    ]

    // MARK: The glyph

    @Test func eachOpeningHasItsSubject() {
        for (body, subject) in Self.bodies { #expect(Subject(body) == subject, "\(body)") }
        #expect(Set(Self.bodies.map(\.subject)) == Set(Subject.allCases), "vacuity: each is there")
    }

    /// Any other sentence is just a message: a near miss, other words, or
    /// one of the openings further on.
    @Test(arguments: ["", " ", "A sentence this iPhone does not know", "A Claude session finishedly", "A Claude session started",
                      "Claude is waiting for your answer", "Claude is asking you a questionnaire", "Connection was downgraded",
                      "Claude sessions finished — none still working", " 3 Claude sessions finished", " Claude sessions finished",
                      "three Claude sessions finished",
                      "3 Claude sessions finishing", "3Claude sessions finished", "3 Claude sessions", "a claude session finished",
                      "Note: A Claude session finished", "Session: Claude is waiting for you"])
    func anyOtherSentenceIsJustAMessage(_ body: String) {
        #expect(Subject(body) == .message)
        let alert = PhoneAlert(body: body, lane: .session, firedAt: .now)
        #expect(alert.symbol == "envelope" && alert.symbol != AlertWire.Lane.session.symbol)
    }

    /// The flag is for a finished session alone; each subject has a glyph of
    /// its own, none of them the bell or a severity's.
    @Test func eachSubjectHasItsOwnGlyph() {
        #expect(Subject.allCases.map(\.symbol) == ["flag.checkered", "ellipsis.bubble", "questionmark.bubble", "wifi.exclamationmark", "envelope"])
        #expect(Subject.finished.symbol == AlertWire.Lane.session.symbol, "the Mac panel's flag")
        let others: [String] = [AlertWire.Lane.lid.symbol] + PhoneSeverity.allCases.compactMap(\.symbol)
        for subject in Subject.allCases {
            #expect(UIImage(systemName: subject.symbol) != nil, "\(subject)")
            #expect(!others.contains { $0.hasPrefix(subject.symbol) }, "\(subject)")
        }
    }

    /// In the lid lane there is the bell, whatever the words; the Mac's test
    /// message comes in that lane, and looks as a lid alert does. The kind
    /// and the severity are the lane's in every case.
    @Test @MainActor func aLidAlertHasTheBellWhateverItSays() {
        for (body, subject) in Self.bodies {
            let lid = PhoneAlert(body: body, lane: .lid, firedAt: .now)
            #expect(lid.symbol == "bell" && lid.symbol == AlertWire.Lane.lid.symbol, "\(body)")
            #expect(PhoneAlert(body: body, lane: .session, firedAt: .now).symbol == subject.symbol)
            #expect(AlertRow(alert: lid, time: AlertTime(drawn: "", spoken: "now")).spoken == "Warning: Lid alert, now. \(body)")
        }
    }

    // MARK: The Mac's source text

    static let policyFile = "Sources/NapCat/LidGuardPolicy.swift"

    /// The kinds `messageBody` writes, each with the literals of its case
    /// that open a sentence: those that begin with a capital or with a count.
    static func openings(in policy: String) throws -> [String: [String]] {
        let code = CloudKitStructureTests.codeOnly(policy)
        let body: String = try #require(CloudKitStructureTests.body(after: "static func messageBody(kind: LidGuardMessageKind, clockTime: String) -> String {", in: code))
        let start = try #require(body.range(of: "switch kind {"))
        let literal = try Regex(#""((?:[^"\\]|\\.)*)""#, as: (Substring, Substring).self)
        var found: [String: [String]] = [:]
        for part in body[start.upperBound...].components(separatedBy: "\n        case .").dropFirst() {
            let kind = String(part.prefix { $0.isLetter })
            let literals: [String] = part.matches(of: literal).map { String($0.output.1) }
            found[kind] = literals.filter { $0.first?.isUppercase == true || $0.hasPrefix("\\(folded)") }
        }
        return found
    }

    /// The Mac's five kinds and how each begins, with the subject the phone
    /// reads there. A kind added, or an opening changed, fails this: then
    /// change `AlertSentence.Subject` with it. AMENDED (#420, deliberate):
    /// the folded finish's literal ends with its opening words, where a
    /// project may follow (was: with the dash after them).
    static let mac: [String: [String: Subject]] = [
        "lidAlert": ["This Mac started going to sleep at \\(clockTime) while ": .message],
        "test": ["Test message (\\(clockTime)). ntfy push works — ": .message],
        "sessionFinished": ["A Claude session finished": .finished, "\\(folded) Claude sessions finished": .finished],
        "needsAttention": ["Claude is asking you a question": .asking, "Claude is waiting for you": .waiting],
        "connectionRestored": ["Connection was down \\(max(1, minutes)) min.": .reconnected],
    ]

    @Test func theOpeningsAreTheMacs() throws {
        let policy = try String(contentsOf: CloudKitStructureTests.repoRoot.appendingPathComponent(Self.policyFile), encoding: .utf8)
        let found = try Self.openings(in: policy)
        #expect(found.mapValues { $0.sorted() } == Self.mac.mapValues { $0.keys.sorted() }, "the Mac's openings changed: change the phone's")
        for (kind, openings) in Self.mac {
            for (opening, subject) in openings {
                let body: String = opening.replacingOccurrences(of: "\\(folded)", with: "3").replacingOccurrences(of: "\\(clockTime)", with: "17:36")
                    .replacingOccurrences(of: "\\(max(1, minutes))", with: "14")
                #expect(!body.contains("\\("), "\(kind): an insertion this test does not know")
                #expect(Subject(body) == subject, "\(kind): \(body)")
            }
        }
        // The kinds' lanes: the test message goes with the lid alert.
        let flat = SettingsReachabilityTests.flat(policy)
        #expect(flat.contains("case .lidAlert, .test: return .lid case .sessionFinished, .needsAttention, .connectionRestored: return .session"))
        // The dash the drawn text keeps off a line's beginning is the Mac's.
        #expect(flat.contains("\" — \" + stillWorkingPhrase(stillWorking)"))
        for mutant in [policy.replacingOccurrences(of: "\"A Claude session finished\"", with: "\"One Claude session finished\""),
                       policy.replacingOccurrences(of: "\"Claude is waiting for you\"", with: "\"Claude waits for you\""),
                       policy.replacingOccurrences(of: "        case .test:\n            return \"Test", with: "        case .bye:\n            return \"Bye\"\n        case .test:\n            return \"Test")] {
            #expect(mutant != policy, "a mutation did not apply")
            #expect(try Self.openings(in: mutant).mapValues { $0.sorted() } != Self.mac.mapValues { $0.keys.sorted() })
        }
    }

    /// The marks a name stands between are the ones the Mac writes, straight
    /// after a named kind's opening words. A mark changed there fails this:
    /// then change `AlertSentence.nameMarks` with it.
    @Test func theMarksAreTheMacs() throws {
        let policy = SettingsReachabilityTests.flat(
            try String(contentsOf: CloudKitStructureTests.repoRoot.appendingPathComponent(Self.policyFile), encoding: .utf8))
        let lines = [#"static let nameOpeningMark = "\u{201C}""#, #"static let nameClosingMark = "\u{201D}""#,
                     #"return " in " + nameOpeningMark + project.text + nameClosingMark"#]
        for line in lines { #expect(policy.contains(line), "the Mac's marks changed: change the phone's") }
        #expect(AlertSentence.names("garden", in: "\u{201C}garden\u{201D}"))
        for (body, _) in Self.named { #expect(AlertSentence.names("garden", in: body), "\(body)") }
    }

    // MARK: Where a line may break

    /// Only spaces change, and only into spaces that hold: everything read
    /// back is the Mac's text.
    @Test func theDrawnWordsAreTheMacs() {
        for (body, _) in Self.bodies {
            let drawn = AlertSentence.drawn(body)
            #expect(drawn.replacingOccurrences(of: "\u{A0}", with: " ") == body)
            #expect(drawn.count == body.count)
        }
        let drawn: [String: String] = [
            "Claude is waiting for you — 12 min in — 1 other still working": "Claude is waiting for you~— 12~min~in~— 1~other still working",
            "3 Claude sessions finished — none still working": "3~Claude sessions finished~— none still working",
            "Connection was down 14 min. 2 session alerts delivered late.": "Connection was down 14~min. 2~session alerts delivered late.",
            // Only "min in" stands together, not every "in".
            "Claude is asking you a question — 4 min in": "Claude is asking you a question~— 4~min~in",
            "a minute in all, a min or 2 in a row": "a minute in all, a min or 2~in a row",
            // A time counts nothing.
            "going to sleep at 17:36 while 1 Claude Code task": "going to sleep at 17:36 while 1~Claude Code task",
            "": "", " ": " ", "12": "12", "12 ": "12 ", "— 12  min": "— 12  min",
        ]
        for (body, want) in drawn { #expect(AlertSentence.drawn(body) == want.replacingOccurrences(of: "~", with: "\u{A0}"), "\(body)") }
    }

    /// VoiceOver hears the severity, the kind, when it came, and then the
    /// Mac's words exactly.
    @Test @MainActor func voiceOverReadsTheMacsWords() {
        for (body, _) in Self.bodies {
            let row = AlertRow(alert: PhoneAlert(body: body, lane: .session, firedAt: .now), time: AlertTime(drawn: "2 min. ago", spoken: "2 minutes ago"))
            #expect(row.spoken == "Session alert, 2 minutes ago. \(body)")
            #expect(!row.spoken.contains("\u{A0}") && !row.spoken.contains(AlertSentence.breakPoint))
        }
    }

    /// Drawn, at every text size, on a small and a large iPhone: no word is
    /// broken, a number is on its word's line, and no line begins with a dash.
    /// AMENDED (#426, deliberate): read against the string as it is drawn,
    /// break points and all, which draw nothing themselves (was: against the
    /// sentence without them).
    @Test(arguments: DynamicTypeSize.allCases) @MainActor func theWordsAreWholeOnEveryLine(_ size: DynamicTypeSize) throws {
        for width in AlertRowTests.widths {
            for (body, _) in Self.bodies {
                let texts = try AlertRowTests.read(body, width: width, size: size)
                let text = AlertSentence.breakable(AlertSentence.drawn(body))
                let drawn = Array(text.utf16)
                #expect(texts.sentence.broken(in: text).isEmpty, "\(width): \(texts.sentence.broken(in: text))")
                let there: Set<Int> = Set(texts.sentence.lines.flatMap { $0 })
                let unseen: [UInt16] = [0x20] + AlertSentence.breakPoint.utf16
                #expect(drawn.indices.allSatisfy { there.contains($0) || unseen.contains(drawn[$0]) }, "\(width): '\(body)' is cut")
                for line in texts.sentence.lines {
                    #expect(drawn[try #require(line.first)] != 0x2014, "\(width): a line of '\(body)' begins with a dash")
                }
                #expect(texts.kind.broken(in: "Session alert").isEmpty && texts.time.broken(in: AlertRowTests.time.drawn).isEmpty, "\(width)")
            }
        }
    }
}
