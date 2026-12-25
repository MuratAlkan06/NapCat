// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// What a session alert says with a project name and without one, and what
/// each road then carries: the iCloud record, and the ntfy request.
struct AlertProjectSentenceTests {
    static let clock = "22:49"
    static let destination = NtfyDestination(server: "https://ntfy.sh", topic: "napcat-test-8f3k2p")
    static let firedAt = Date(timeIntervalSince1970: 1_800_000_321.25)

    struct SentenceRow: Sendable, CustomTestStringConvertible {
        let kind: LidGuardMessageKind
        let sentence: String
        init(_ kind: LidGuardMessageKind, _ sentence: String) {
            self.kind = kind
            self.sentence = sentence
        }
        var testDescription: String { sentence }
    }

    static func label(_ text: String) throws -> AlertProjectLabel { try AlertProjectLabelTests.label(text) }
    static func sentence(_ kind: LidGuardMessageKind) -> String { LidGuardPolicy.messageBody(kind: kind, clockTime: clock) }

    // MARK: Without a name

    /// Every sentence of an alert that names no project, frozen: each kind
    /// with each of its tails. The list was written once, from the sentences
    /// as they were before an alert could name a project, and is never
    /// rebuilt from the code.
    static let unnamed: [SentenceRow] = [
        SentenceRow(.test,
                    "Test message (22:49). ntfy push works — this is how the lid-close and session alerts will reach you."),
        SentenceRow(.lidAlert(busySessionCount: 0),
                    "This Mac started going to sleep at 22:49 while a Claude Code task was still running, and Stay Awake is off."),
        SentenceRow(.lidAlert(busySessionCount: 1),
                    "This Mac started going to sleep at 22:49 while 1 Claude Code task was still running, and Stay Awake is off."),
        SentenceRow(.lidAlert(busySessionCount: 2),
                    "This Mac started going to sleep at 22:49 while 2 Claude Code tasks were still running, and Stay Awake is off."),
        SentenceRow(.sessionFinished(minutes: nil, folded: 1, stillWorking: 0),
                    "A Claude session finished — none still working"),
        SentenceRow(.sessionFinished(minutes: nil, folded: 1, stillWorking: 1),
                    "A Claude session finished — 1 still working"),
        SentenceRow(.sessionFinished(minutes: nil, folded: 1, stillWorking: 3),
                    "A Claude session finished — 3 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 1, stillWorking: 0),
                    "A Claude session finished after 42 min — none still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 1, stillWorking: 1),
                    "A Claude session finished after 42 min — 1 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 1, stillWorking: 3),
                    "A Claude session finished after 42 min — 3 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 2, stillWorking: 0),
                    "2 Claude sessions finished — none still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 2, stillWorking: 1),
                    "2 Claude sessions finished — 1 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 2, stillWorking: 3),
                    "2 Claude sessions finished — 3 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 12, stillWorking: 0),
                    "12 Claude sessions finished — none still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 12, stillWorking: 1),
                    "12 Claude sessions finished — 1 still working"),
        SentenceRow(.sessionFinished(minutes: 42, folded: 12, stillWorking: 3),
                    "12 Claude sessions finished — 3 still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0),
                    "Claude is waiting for you"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1),
                    "Claude is waiting for you — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3),
                    "Claude is waiting for you — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 1 Bash permission prompt"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 1 Bash permission prompt — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 1 Bash permission prompt — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 2 Edit permission prompts"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 2 Edit permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 2 Edit permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 3 permission prompts"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 3 permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 3 permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0),
                    "Claude is waiting for you — 12 min in"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1),
                    "Claude is waiting for you — 12 min in — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3),
                    "Claude is waiting for you — 12 min in — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 12 min in — 1 Bash permission prompt"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 12 min in — 1 Bash permission prompt — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(bash: 1)),
                    "Claude is waiting for you — 12 min in — 1 Bash permission prompt — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 12 min in — 2 Edit permission prompts"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 12 min in — 2 Edit permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(edit: 2)),
                    "Claude is waiting for you — 12 min in — 2 Edit permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 12 min in — 3 permission prompts"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 12 min in — 3 permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(write: 1, read: 2)),
                    "Claude is waiting for you — 12 min in — 3 permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, questions: 1),
                    "Claude is asking you a question"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, questions: 1),
                    "Claude is asking you a question — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, questions: 1),
                    "Claude is asking you a question — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 1 Bash permission prompt"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 1 Bash permission prompt — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 1 Bash permission prompt — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 2 Edit permission prompts"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 2 Edit permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 2 Edit permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 3 permission prompts"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 1, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 3 permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 3 permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, questions: 1),
                    "Claude is asking you a question — 12 min in"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, questions: 1),
                    "Claude is asking you a question — 12 min in — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, questions: 1),
                    "Claude is asking you a question — 12 min in — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 12 min in — 1 Bash permission prompt"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 12 min in — 1 Bash permission prompt — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(bash: 1), questions: 1),
                    "Claude is asking you a question — 12 min in — 1 Bash permission prompt — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 2 Edit permission prompts"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 2 Edit permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(edit: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 2 Edit permission prompts — 3 others still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 3 permission prompts"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 3 permission prompts — 1 other still working"),
        SentenceRow(.needsAttention(minutes: 12, stillWorking: 3, prompts: WaitingPromptCounts(write: 1, read: 2), questions: 1),
                    "Claude is asking you a question — 12 min in — 3 permission prompts — 3 others still working"),
        SentenceRow(.connectionRestored(minutes: 14, deliveredLate: 1, dropped: 0, lidMissed: 0),
                    "Connection was down 14 min. 1 session alert delivered late."),
        SentenceRow(.connectionRestored(minutes: 14, deliveredLate: 3, dropped: 0, lidMissed: 0),
                    "Connection was down 14 min. 3 session alerts delivered late."),
        SentenceRow(.connectionRestored(minutes: 750, deliveredLate: 0, dropped: 1, lidMissed: 0),
                    "Connection was down 750 min. 1 session alert dropped."),
        SentenceRow(.connectionRestored(minutes: 750, deliveredLate: 0, dropped: 4, lidMissed: 0),
                    "Connection was down 750 min. 4 session alerts dropped."),
        SentenceRow(.connectionRestored(minutes: 2, deliveredLate: 0, dropped: 0, lidMissed: 1),
                    "Connection was down 2 min. 1 lid alert missed."),
        SentenceRow(.connectionRestored(minutes: 2, deliveredLate: 0, dropped: 0, lidMissed: 2),
                    "Connection was down 2 min. 2 lid alerts missed."),
        SentenceRow(.connectionRestored(minutes: 63, deliveredLate: 2, dropped: 5, lidMissed: 3),
                    "Connection was down 63 min. 2 session alerts delivered late. 5 session alerts dropped. 3 lid alerts missed."),
    ]

    @Test func withoutANameEverySentenceIsWhatItWas() {
        #expect(Self.unnamed.count == 71)
        for row in Self.unnamed {
            #expect(row.kind.project == nil)
            #expect(Self.sentence(row.kind) == row.sentence)
            #expect(!row.sentence.contains("on this Mac") && !row.sentence.contains("\u{201C}"))
        }
    }

    /// And its record and its request: three fields, four headers, and the
    /// one body both carry.
    @Test func withoutANameTheRecordAndTheRequestAreWhatTheyWere() throws {
        for row in Self.unnamed {
            let payload = CloudKitMessageSender.makePayload(kind: row.kind, firedAt: Self.firedAt)
            let record = CloudKitMessageSender.makeRecord(payload)
            #expect(Set(record.allKeys()) == ["body", "lane", "firedAt"], "\(row.sentence)")
            #expect(record["body"] as? String == LidGuardPolicy.messageBody(kind: row.kind, clockTime: LidGuardPolicy.clockTime(Self.firedAt)))
            #expect(record["firedAt"] as? Date == Self.firedAt)
            try Self.expectRequest(row.kind)
        }
    }

    // MARK: With a name

    /// Literal sentences of a named alert, never rebuilt from the code.
    static func named() throws -> [SentenceRow] {
        let garden = try label("garden")
        let bash = WaitingPromptCounts(bash: 1), mixed = WaitingPromptCounts(write: 1, read: 2)
        return [
            SentenceRow(.sessionFinished(minutes: 42, folded: 1, stillWorking: 0, project: garden),
                        "A Claude session finished in “garden” after 42 min — none still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: 42, folded: 1, stillWorking: 1, project: garden),
                        "A Claude session finished in “garden” after 42 min — 1 still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: nil, folded: 1, stillWorking: 0, project: garden),
                        "A Claude session finished in “garden” — none still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: nil, folded: 1, stillWorking: 3, project: garden),
                        "A Claude session finished in “garden” — 3 still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: 42, folded: 2, stillWorking: 0, project: garden),
                        "2 Claude sessions finished in “garden” — none still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: nil, folded: 2, stillWorking: 1, project: garden),
                        "2 Claude sessions finished in “garden” — 1 still working on this Mac"),
            SentenceRow(.sessionFinished(minutes: nil, folded: 12, stillWorking: 3, project: garden),
                        "12 Claude sessions finished in “garden” — 3 still working on this Mac"),
            SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, project: garden),
                        "Claude is waiting for you in “garden”"),
            SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, project: garden),
                        "Claude is waiting for you in “garden” — 12 min in"),
            SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, project: garden),
                        "Claude is waiting for you in “garden” — 12 min in — 1 other still working on this Mac"),
            SentenceRow(.needsAttention(minutes: nil, stillWorking: 3, project: garden),
                        "Claude is waiting for you in “garden” — 3 others still working on this Mac"),
            SentenceRow(.needsAttention(minutes: 12, stillWorking: 0, prompts: bash, project: garden),
                        "Claude is waiting for you in “garden” — 12 min in — 1 Bash permission prompt"),
            SentenceRow(.needsAttention(minutes: 12, stillWorking: 1, prompts: mixed, project: garden),
                        "Claude is waiting for you in “garden” — 12 min in — 3 permission prompts — 1 other still working on this Mac"),
            SentenceRow(.needsAttention(minutes: nil, stillWorking: 0, questions: 1, project: garden),
                        "Claude is asking you a question in “garden”"),
            SentenceRow(.needsAttention(minutes: 3, stillWorking: 0, questions: 1, project: garden),
                        "Claude is asking you a question in “garden” — 3 min in"),
            SentenceRow(.needsAttention(minutes: 3, stillWorking: 1, prompts: bash, questions: 1, project: garden),
                        "Claude is asking you a question in “garden” — 3 min in — 1 Bash permission prompt — 1 other still working on this Mac"),
        ]
    }

    @Test func aNamedAlertsSentenceIsThisOne() throws {
        for row in try Self.named() { #expect(Self.sentence(row.kind) == row.sentence) }
    }

    /// What stands between the marks, and the sentence without it; nil when
    /// the marks do not stand there once each, in order.
    static func split(_ sentence: String) -> (name: String, outside: String)? {
        let opened = sentence.components(separatedBy: "\u{201C}")
        guard opened.count == 2 else { return nil }
        let closed = opened[1].components(separatedBy: "\u{201D}")
        guard closed.count == 2 else { return nil }
        return (closed[0], opened[0] + "\u{201C}\u{201D}" + closed[1])
    }

    /// The four openings, byte for byte, each before a space.
    static let openings = ["A Claude session finished ", " Claude sessions finished ", "Claude is waiting for you ", "Claude is asking you a question "]

    /// A name stays between its marks, whatever words it is made of: what
    /// stands outside them is the sentence of any other name, and it begins
    /// with one of the four openings.
    @Test(arguments: ["after 5 min", "1 still working", "none still working on this Mac", "a - b", "12 min in", "Claude", "7"])
    func aNameStaysBetweenItsMarks(text: String) throws {
        let label = try Self.label(text)
        for row in try Self.named() {
            let kind = LidGuardPolicy.naming(row.kind, label)
            let parts = try #require(Self.split(Self.sentence(kind)), "each mark stands once")
            let reference = try #require(Self.split(row.sentence))
            #expect(parts.name == text)
            #expect(parts.outside == reference.outside)
            let start = parts.outside.drop { $0.isASCII && $0.isNumber }
            #expect(Self.openings.filter { start.hasPrefix($0 + "in \u{201C}\u{201D}") }.count == 1, "\(parts.outside)")
            #expect((start.count < parts.outside.count) == start.hasPrefix(Self.openings[1]), "a count leads the folded one alone")
        }
    }

    // MARK: The fit

    /// The longest name each sentence takes: 100 UTF-8 bytes from its first
    /// byte through the closing mark, and one byte more goes out unnamed.
    @Test func aNameIsAttachedOnlyWhereItsSentenceFits() throws {
        func finished(_ folded: Int) -> LidGuardMessageKind { .sessionFinished(minutes: 42, folded: folded, stillWorking: 1) }
        let asking = LidGuardMessageKind.needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(bash: 2), questions: 1)
        let waiting = LidGuardMessageKind.needsAttention(minutes: 12, stillWorking: 1)
        let rows: [(name: String, kind: LidGuardMessageKind, longest: Int)] = [
            ("asking", asking, 59), ("nine finished", finished(9), 64), ("ten finished", finished(10), 63),
            ("99 finished", finished(99), 63), ("100 finished", finished(100), 62),
            ("waiting", waiting, 64), ("one finished", finished(1), 64),
        ]
        for row in rows {
            let fits = LidGuardPolicy.naming(row.kind, try Self.label(String(repeating: "a", count: row.longest)))
            #expect(fits.project?.text.utf8.count == row.longest, "\(row.name)")
            let sentence = Self.sentence(fits)
            let through = try #require(sentence.range(of: "\u{201D}")?.upperBound)
            #expect(sentence[..<through].utf8.count <= 100, "\(row.name)")
            guard row.longest < ApprovalProjectLabel.maxByteCount else { continue }
            #expect(sentence[..<through].utf8.count == 100, "\(row.name): the longest one uses every byte")
            let left = LidGuardPolicy.naming(row.kind, try Self.label(String(repeating: "a", count: row.longest + 1)))
            #expect(left == row.kind && left.project == nil, "\(row.name): one byte more is left out, never cut")
            #expect(Self.sentence(left) == Self.sentence(row.kind))
            #expect(CloudKitMessageSender.makeRecord(CloudKitMessageSender.makePayload(kind: left, firedAt: Self.firedAt)).allKeys().count == 3)
        }
        #expect(LidGuardPolicy.namedSentenceMaxBytes == 100)
    }

    /// Only the two session kinds take a name; no name changes no kind.
    @Test func theOtherKindsNeverTakeAName() throws {
        let garden = try Self.label("garden")
        var others = 0
        for row in Self.unnamed {
            #expect(LidGuardPolicy.naming(row.kind, nil) == row.kind)
            switch row.kind {
            case .lidAlert, .test, .connectionRestored:
                #expect(LidGuardPolicy.naming(row.kind, garden) == row.kind)
                others += 1
            case .sessionFinished, .needsAttention:
                #expect(LidGuardPolicy.naming(row.kind, garden).project == garden)
            }
        }
        #expect(others == 11, "non-vacuity")
    }

    // MARK: The roads

    /// The ntfy request of a kind: its four headers with the kind's own
    /// values and no other, and the sentence as its body.
    static func expectRequest(_ kind: LidGuardMessageKind) throws {
        let body = sentence(kind)
        let request = try #require(NtfyMessageSender.makeRequest(destination: destination, kind: kind, body: body))
        let values: (priority: String, tags: String) = switch kind {
        case .lidAlert, .test: ("urgent", "zzz,warning")
        case .sessionFinished: ("high", "white_check_mark")
        case .needsAttention: ("high", "raised_hand")
        case .connectionRestored: ("high", "signal_strength")
        }
        let headers: [String: String] = ["Title": "NapCat", "Priority": values.priority, "Tags": values.tags,
                                         "Content-Type": "text/plain; charset=utf-8"]
        #expect(request.allHTTPHeaderFields == headers, "\(body)")
        #expect(request.httpBody == Data(body.utf8))
        #expect(request.url?.absoluteString == "https://ntfy.sh/napcat-test-8f3k2p")
    }

    /// A named alert's record has the name in one more field, a plain String
    /// of the label's own bytes, the ones between the marks of its body; its
    /// body is the ntfy body, and no ntfy header holds the name.
    @Test func bothRoadsCarryTheSameNamedAlert() throws {
        for row in try Self.named() {
            let payload = CloudKitMessageSender.makePayload(kind: row.kind, firedAt: Self.firedAt)
            let record = CloudKitMessageSender.makeRecord(payload)
            #expect(Set(record.allKeys()) == ["body", "lane", "firedAt", "project"])
            #expect(record.encryptedValues.allKeys().allSatisfy { !["body", "lane", "firedAt", "project"].contains($0) }, "plain fields")
            let body = try #require(record["body"] as? String)
            let project = try #require(record["project"] as? String)
            #expect(Array(project.utf8) == Array("garden".utf8))
            #expect(Self.split(body)?.name == project)
            #expect(record["lane"] as? String == "session" && record["firedAt"] as? Date == Self.firedAt)
            #expect(payload.recordName == "session-1800000321250", "the name is in no record name")
            #expect(body == LidGuardPolicy.messageBody(kind: row.kind, clockTime: LidGuardPolicy.clockTime(Self.firedAt)))
            try Self.expectRequest(row.kind)
            let request = try #require(NtfyMessageSender.makeRequest(destination: Self.destination, kind: row.kind, body: body))
            #expect(request.httpBody == Data(body.utf8), "one body on both roads")
            for (header, value) in request.allHTTPHeaderFields ?? [:] {
                #expect(!header.contains("garden") && !value.contains("garden"), "\(header)")
            }
        }
    }

    /// iCloud refusing a named record is the send failure it always was: one
    /// save, no second one without the field, and ntfy carries the same
    /// sentence.
    @Test func aRefusedNamedRecordFallsBackWithTheSameSentence() throws {
        let kind = LidGuardMessageKind.sessionFinished(minutes: 42, folded: 1, stillWorking: 1, project: try Self.label("garden"))
        let refusal = CloudKitRecordRefusal(error: CKError(.invalidArguments))
        let store = FakeAlertStore(saveError: refusal)
        let direct = OutcomeLog()
        CloudKitMessageSender(isEntitled: { true }, makeStore: { store }).send(kind, to: Self.destination, at: Self.firedAt) { direct.append($0) }
        #expect(direct.values.count == 1)
        guard case .sendFailed = direct.values.first else {
            Issue.record("a refused record is a failed send, got \(direct.values)")
            return
        }
        #expect(store.saved.count == 1 && store.saved.first?.project == kind.project)

        let second = FakeAlertStore(saveError: refusal)
        let ntfy = RecordingMessageSender()
        let defaults = ScratchDefaults()
        defer { defaults.discard() }
        defaults.set(true, forKey: DefaultsKey.phoneTransportEnabled)
        let composite = CompositeMessageSender(
            ntfy: ntfy, phone: CloudKitMessageSender(isEntitled: { true }, makeStore: { second }), defaults: defaults, isEntitled: { true })
        let outcomes = OutcomeLog()
        composite.send(kind, to: Self.destination, at: Self.firedAt) { outcomes.append($0) }
        #expect(second.saved.count == 1, "one save")
        #expect(ntfy.sends.map(\.kind) == [kind], "ntfy carries the same named alert")
        #expect(outcomes.values == [.accepted])
    }
}
