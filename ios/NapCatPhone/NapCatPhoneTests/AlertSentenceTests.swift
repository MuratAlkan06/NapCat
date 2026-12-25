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

    /// Every shape of sentence the Mac sends, with short and long counts.
    static let bodies: [(body: String, subject: Subject)] = [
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
            #expect(!row.spoken.contains("\u{A0}"))
        }
    }

    /// Drawn, at every text size, on a small and a large iPhone: no word is
    /// broken, a number is on its word's line, and no line begins with a dash.
    @Test(arguments: DynamicTypeSize.allCases) @MainActor func theWordsAreWholeOnEveryLine(_ size: DynamicTypeSize) throws {
        for width in AlertRowTests.widths {
            for (body, _) in Self.bodies {
                let texts = try AlertRowTests.read(body, width: width, size: size)
                let drawn = Array(AlertSentence.drawn(body).utf16)
                #expect(texts.sentence.broken(in: AlertSentence.drawn(body)).isEmpty, "\(width): \(texts.sentence.broken(in: AlertSentence.drawn(body)))")
                let there: Set<Int> = Set(texts.sentence.lines.flatMap { $0 })
                #expect(drawn.indices.allSatisfy { there.contains($0) || drawn[$0] == 0x20 }, "\(width): '\(body)' is cut")
                for line in texts.sentence.lines {
                    #expect(drawn[try #require(line.first)] != 0x2014, "\(width): a line of '\(body)' begins with a dash")
                }
                #expect(texts.kind.broken(in: "Session alert").isEmpty && texts.time.broken(in: AlertRowTests.time.drawn).isEmpty, "\(width)")
            }
        }
    }
}
