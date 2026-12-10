import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// The request screen draws a Bash prompt's command decoded from the
/// record's copy, in a field of its own (#334): the inbox holds a prompt
/// only when its copy reads as a Bash command, so a record that does not is
/// not listed, opens no screen and takes no answer; the lines under the
/// command and what VoiceOver reads come from the decoded values alone; and
/// the decision is signed over the record's three fields as before.
@MainActor
@Suite struct DecodedCommandTests {
    typealias F = RequestFixtures

    /// A request with these shown fields, created at `createdAt`.
    static func request(_ low: UInt64, tool: String = "Bash", preview: String, label: String = "napcat",
                        createdAt: Date = TestClock().now) -> PendingRequest {
        PendingRequest(id: F.id(low), toolName: tool, inputPreview: preview, projectLabel: label,
                       createdAt: createdAt, expiresAt: createdAt.addingTimeInterval(F.ttl))!
    }

    /// A copy whose command holds a double quote, a backslash and a line
    /// feed, with a timeout.
    static let trickyPreview = #"{"command":"echo \"a\\b\"\nls","timeout":5000}"#
    static let trickyCommand = "echo \"a\\b\"\nls"

    /// Records the phone does not hold, each with what keeps it out.
    static let notHeld: [(note: String, tool: String, preview: String, label: String)] = [
        ("another tool, a Bash copy", "Read", #"{"command":"git status"}"#, "napcat"),
        ("a description member", "Bash", #"{"command":"git status","description":"Show the tree"}"#, "napcat"),
        ("an unknown member", "Bash", #"{"command":"git status","shell":"zsh"}"#, "napcat"),
        ("a tab in the command", "Bash", #"{"command":"git\tstatus"}"#, "napcat"),
        ("a command outside ASCII", "Bash", "{\"command\":\"echo caf\u{E9}\"}", "napcat"),
        ("a blank command", "Bash", #"{"command":"   "}"#, "napcat"),
        ("a label holding a line feed", "Bash", #"{"command":"git status"}"#, "de\nmo"),
    ]

    // MARK: Held only when decoded

    @Test func onlyARequestThatDecodesIsHeldAndAnswered() async {
        let clock = TestClock()
        let gate = ScriptedBiometricGate()
        let writer = RecordingDecisionWriter()
        let inbox = RequestInbox(writer: writer, biometrics: gate, keyring: F.pairedKeyring(), clock: { clock.now })
        let good = F.request(1, createdAt: clock.now)
        let others: [PendingRequest] = Self.notHeld.enumerated().map { index, row in
            Self.request(UInt64(index + 2), tool: row.tool, preview: row.preview, label: row.label, createdAt: clock.now)
        }
        inbox.receive([good] + others)
        #expect(inbox.requests.map(\.id) == [good.id], "the good request alone")
        #expect(inbox.pendingRequests.map(\.id) == [good.id])
        for (other, row) in zip(others, Self.notHeld) {
            #expect(inbox.status(of: other.id) == nil, "\(row.note)")
            #expect(inbox.phase(of: other.id) == nil, "\(row.note)")
            await inbox.allow(other.id)
            await inbox.deny(other.id)
        }
        let before: [PhoneDecision] = await writer.written
        #expect(gate.requests.isEmpty, "no match asked for a request not held")
        #expect(before.isEmpty, "nothing written for a request not held")
        await inbox.allow(good.id)
        let after: [PhoneDecision] = await writer.written
        #expect(gate.requests.count == 1, "vacuity: the held one asks for its match")
        #expect(after.map(\.promptID) == [good.id], "vacuity: the held one is written once")
    }

    /// The same copies as whole records, read by the strict reader: each is
    /// a request, and none is held.
    @Test func wellFormedRecordsThatDoNotDecodeAreNotHeld() {
        typealias Record = CloudKitRequestRecordTests
        let inbox = F.inbox(TestClock())
        let records = Self.notHeld.enumerated().map { index, row in
            Record.macRecord(name: F.id(UInt64(index + 2)).hex,
                             values: [.toolName: row.tool as NSString, .inputPreview: row.preview as NSString,
                                      .projectLabel: row.label as NSString])
        }
        let requests: [PendingRequest] = records.compactMap(CloudKitAlertSource.pendingRequest(from:))
        #expect(requests.count == Self.notHeld.count, "vacuity: each is a well-formed record")
        inbox.receive(requests)
        #expect(inbox.requests.isEmpty)
        inbox.receive([Record.macRecord()].compactMap(CloudKitAlertSource.pendingRequest(from:)))
        #expect(inbox.requests.map(\.id) == [Record.id], "vacuity: a record that decodes is held")
    }

    /// The entry holds the decoded command, its exact bytes, and the timeout.
    @Test func theEntryHoldsTheDecodedCommand() throws {
        let clock = TestClock()
        let inbox = F.inbox(clock)
        let request = Self.request(1, preview: Self.trickyPreview, createdAt: clock.now)
        inbox.receive([request])
        let entry = try #require(inbox.entries[request.id])
        #expect(Array(entry.decoded.command.utf8) == Array(Self.trickyCommand.utf8))
        #expect(entry.decoded.timeoutMilliseconds == 5_000)
        #expect(!entry.decoded.runsInBackground)
        #expect(entry.request == request, "the record is kept as received")
    }

    // MARK: What is drawn and spoken

    static func decoded(_ preview: String) throws -> ApprovalDecodedCommand {
        try #require(ApprovalDecodedCommand.decode(toolName: "Bash", inputPreview: preview, projectLabel: "napcat"))
    }

    @Test func theOptionLinesSayTheTimeoutThenTheBackground() throws {
        let timeout: String = "Timeout — " + String(5_000) + " ms"
        let background = "Background — runs in the background"
        #expect(PendingRequestScreen.optionLines(try Self.decoded(#"{"command":"npm test"}"#)).isEmpty)
        #expect(PendingRequestScreen.optionLines(try Self.decoded(#"{"command":"npm test","run_in_background":false}"#)).isEmpty)
        #expect(PendingRequestScreen.optionLines(try Self.decoded(#"{"command":"npm test","timeout":5000}"#)) == [timeout])
        #expect(PendingRequestScreen.optionLines(try Self.decoded(#"{"command":"npm test","run_in_background":true}"#)) == [background])
        #expect(PendingRequestScreen.optionLines(try Self.decoded(#"{"run_in_background":true,"timeout":5000,"command":"npm test"}"#))
                == [timeout, background])
        #expect(PendingRequestScreen.backgroundLine == background)
    }

    @Test func theCardIsSpokenFromTheDecodedCommand() throws {
        let request = F.request(1, createdAt: TestClock().now)
        let plain = try Self.decoded(request.inputPreview)
        let spoken = PendingRequestScreen.spoken(request, plain)
        #expect(spoken == "Bash permission prompt, project napcat. Command: git status --short")
        for character in ["{", "}", "\\"] {
            #expect(!spoken.contains(character), "'\(character)' spoken")
        }
        let both = try Self.decoded(#"{"command":"npm test","timeout":5000,"run_in_background":true}"#)
        let lines: String = "Timeout — " + String(5_000) + " ms. Background — runs in the background"
        #expect(PendingRequestScreen.spoken(request, both) == "Bash permission prompt, project napcat. Command: npm test. " + lines)
    }

    /// The drawing gives the command back, holds a quoted word with no
    /// escape, and marks only spaces and line feeds.
    @Test func theDrawingIsTheDecodedCommand() throws {
        for preview in [Self.trickyPreview, #"{"command":"echo \"hello\""}"#, #"{"command":"git  status \nmake test"}"#] {
            let command = try Self.decoded(preview).command
            let segments = VisibleWhitespace.segments(command)
            #expect(VisibleWhitespace.source(of: segments) == command, "\(preview)")
            for mark in segments where mark.isMark {
                #expect(mark.source == " " || mark.source == "\n", "a mark at '\(mark.source)'")
            }
        }
        let quoted = try Self.decoded(#"{"command":"echo \"hello\""}"#).command
        let drawn = VisibleWhitespace.segments(quoted).map(\.shown).joined()
        #expect(drawn.contains("\"hello\""))
        #expect(!drawn.contains("\\"), "no escape is drawn")
    }

    // MARK: A tapped push

    @Test func aTappedPushForARecordThatDoesNotDecodeOpensNothing() {
        let clock = TestClock()
        let inbox = F.inbox(clock)
        let bad = Self.request(2, preview: #"{"command":"git status","description":"Show the tree"}"#, createdAt: clock.now)
        inbox.open(bad.id)
        inbox.receive([bad])
        #expect(inbox.opening == nil)
        let good = F.request(1, createdAt: clock.now)
        inbox.open(good.id)
        inbox.receive([good])
        #expect(inbox.opening == good.id, "vacuity: a held one opens")
    }

    // MARK: Signing, as before

    /// The decision is signed over the record's three fields as received,
    /// not over a copy whose input is the decoded command.
    @Test func theDecisionIsSignedOverTheRecordsFields() async throws {
        let (keys, publicKey) = DecisionSignerTests.paired()
        let clock = TestClock()
        let writer = RecordingDecisionWriter()
        let inbox = RequestInbox(writer: writer, biometrics: ScriptedBiometricGate(), keyring: keys.keyring, clock: { clock.now })
        let request = Self.request(1, preview: Self.trickyPreview, createdAt: clock.now)
        inbox.receive([request])
        await inbox.allow(request.id)
        let written: [PhoneDecision] = await writer.written
        let decision = try #require(written.first)
        #expect(MacCheck.verifies(decision, copy: request, publicKey: publicKey))
        let command = try #require(inbox.entries[request.id]?.decoded.command)
        let drawn = try #require(PendingRequest(id: request.id, toolName: request.toolName, inputPreview: command,
                                                projectLabel: request.projectLabel, createdAt: request.createdAt,
                                                expiresAt: request.expiresAt))
        #expect(!MacCheck.verifies(decision, copy: drawn, publicKey: publicKey))
    }

    // MARK: The fixture

    @Test(arguments: FixtureRequestState.allCases)
    func theFixtureDecodesAndEveryFixtureInboxHoldsIt(_ state: FixtureRequestState) {
        #expect(FixtureRequests.decoded.command == "git status --short")
        #expect(FixtureRequests.decoded.timeoutMilliseconds == nil && !FixtureRequests.decoded.runsInBackground)
        let clock = TestClock()
        let inbox = FixtureRequests.inbox(state, now: clock.now, biometrics: ScriptedBiometricGate(), clock: { clock.now })
        #expect(inbox.entries[FixtureRequests.id]?.decoded == FixtureRequests.decoded, "\(state)")
    }
}
