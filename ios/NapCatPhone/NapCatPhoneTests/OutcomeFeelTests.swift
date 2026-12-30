import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The one haptic of an outcome (#413): at the moments VoiceOver is told of
/// it, from the same change, with its severity; a success only for what the
/// screen draws as a confirmation; never as a sheet opens.
@MainActor @Suite struct OutcomeFeelTests {
    nonisolated static let now = ReceiverScreenTests.ageStart
    nonisolated static let camera = CameraState.ready
    nonisolated static let faceID = BiometricAvailability.available(.faceID)

    // MARK: What each change feels like

    static func statuses() -> [RequestStatus] {
        let until = now.addingTimeInterval(400)
        let notes: [RequestNote?] = [nil, .notConfirmed, .unsigned, .unsent, .unconfirmed(.allow), .unconfirmed(.deny)]
        var all: [RequestStatus] = notes.map { .pending(until: until, note: $0) }
        for verdict in ApprovalWire.Verdict.allCases {
            all += [.confirming(verdict), .confirming(verdict, afterUnconfirmed: true), .sending(verdict), .sending(verdict, afterUnconfirmed: true), .sent(verdict)]
        }
        return all + [.answered, .expired, .withdrawn]
    }

    /// A request: a success as it is Sent and never otherwise, a note's own
    /// severity as it comes, and nothing the app does not announce.
    /// AMENDED (#422, deliberate): of any note (was: a warning, as iCloud leaves
    /// the answer unconfirmed).
    /// AMENDED (#442, deliberate): an error for an answer that was not signed
    /// or not saved (was: no error at all).
    @Test func aRequestsHapticIsItsAnnouncements() {
        var felt: [OutcomeFeel: Int] = [:]
        let statuses: [RequestStatus] = Self.statuses() + PendingRequestScreenTests.everyNoteToAnotherEnd
        for old in statuses {
            for new in statuses {
                let feel = PendingRequestScreen.feel(from: old, to: new, at: Self.now, key: .paired)
                #expect((feel == nil) == (PendingRequestScreen.announcement(from: old, to: new, at: Self.now, key: .paired) == nil), "\(old) \(new)")
                if case .sent = new, old != new { #expect(feel == .success) } else { #expect(feel != .success, "\(old) \(new)") }
                if let note = new.note(key: .paired), feel != nil { #expect(feel == OutcomeFeel(note, isConfirmation: false), "\(old) \(new)") }
                if let feel { felt[feel, default: 0] += 1 }
            }
        }
        #expect((felt[.success] ?? 0) > 0 && (felt[.warning] ?? 0) > 0 && (felt[.error] ?? 0) > 0, "\(felt)")
    }

    static func phases() throws -> [PairingCeremony.Phase] {
        let key = try #require(SoftwareEnclave().makeKey()?.publicKey), mac = try #require(FixturePairing.fixtureMac())
        let code = try #require(KeyFingerprint(phoneKey: key, mac: mac))
        return [.scanning, .refused, .confirming, .saving, .waiting(code, until: now), .paired(code), .cancelled, .expired]
            + PairingCeremony.Failure.allCases.map { .failed($0) }
    }

    /// A pairing: a success as it is Paired and never otherwise, a warning as
    /// it is refused, none for one that was cancelled or ran out nor for the
    /// code to compare.
    /// AMENDED (#442, deliberate): a failure's own severity (was: a warning for
    /// each).
    @Test func aPairingsHapticIsItsEnds() throws {
        for old in try Self.phases() {
            for new in try Self.phases() {
                let feel = PairingScreen.feel(from: old, to: new, camera: Self.camera, biometry: Self.faceID)
                let said = PairingScreen.announcement(from: old, to: new, camera: Self.camera, biometry: Self.faceID)
                switch new {
                case .paired: #expect(feel == (said == nil ? nil : .success))
                case .refused: #expect(feel == (said == nil ? nil : .warning), "\(new)")
                case .failed(let failure):
                    let isError: Bool = [.noKey, .notSigned, .alreadyAnswered, .unsent, .notKept].contains(failure)
                    #expect(feel == (said == nil ? nil : isError ? .error : .warning), "\(new)")
                case .scanning, .confirming, .saving, .waiting, .cancelled, .expired: #expect(feel == nil, "\(new)")
                }
            }
        }
    }

    static func card(_ id: String = "a", _ write: ReplyWrite = .none, _ status: ReplyStatusWord? = nil) -> ReplyCard { ReplyScreenTests.card(id, write: write, status: status) }

    /// A line's haptic is its severity's: a success only where it is drawn as
    /// a confirmation, a warning, an error; a note has none, whatever it
    /// says, and neither has a step.
    @Test func aNoteHasNoHaptic() {
        for good in [false, true] {
            #expect(OutcomeFeel(PhoneLine(text: "Expired", severity: .info), isConfirmation: good) == nil)
            #expect(OutcomeFeel(PhoneLine(text: "Not confirmed", severity: .warning), isConfirmation: good) == .warning)
            #expect(OutcomeFeel(PhoneLine(text: "Not sent", severity: .error), isConfirmation: good) == .error)
            #expect(OutcomeFeel(PhoneLine(text: "Sent", severity: .nominal), isConfirmation: good) == (good ? .success : nil))
        }
    }

    /// A reply: a success for Sent and Delivered alone, an error for one that
    /// did not go out or arrive, a warning for one that may not have, none for
    /// a note; nothing the app does not announce; and one for several at once,
    /// the loudest.
    @Test func aRepliesHapticIsItsAnnouncements() {
        let cards: [ReplyCard] = ReplyWrite.allCases.map { Self.card("a", $0) } + ReplyStatusWord.allCases.map { Self.card("a", .none, $0) }
        for old in cards {
            for new in cards {
                let feel = ReplyScreen.feel(from: [old], to: [new])
                guard ReplyScreen.announcement(from: [old], to: [new]) != nil, let line = ReplyScreen.outcome(new) else {
                    #expect(feel == nil)
                    continue
                }
                let good: Bool = new.write == .sent && new.status == nil || new.status == .delivered
                let want: OutcomeFeel? = good ? .success : [.warning: .warning, .error: .error][line.severity]
                #expect(feel == want, "\(line.text)")
                if let status = new.status, [.answeredAtMac, .expired, .withdrawn, .ended].contains(status) { #expect(feel == nil, "\(line.text)") }
            }
        }
        let (sent, unsure, lost) = (Self.card("a", .sent), Self.card("b", .mayHaveLanded), Self.card("c", .none, .notDelivered))
        let over = Self.card("d", .none, .expired)
        #expect(ReplyScreen.feel(from: [], to: [over]) == nil && ReplyScreen.feel(from: [], to: [over, sent]) == .success, "a note is silent among others")
        #expect(ReplyScreen.feel(from: [], to: [sent]) == .success)
        #expect(ReplyScreen.feel(from: [], to: [sent, unsure]) == .warning)
        #expect(ReplyScreen.feel(from: [], to: [lost, unsure, sent]) == .error)
        #expect(ReplyScreen.feel(from: [lost], to: [lost, sent]) == .success, "what was there before says nothing")
        #expect(ReplyScreen.feel(from: [sent], to: [sent]) == nil)
    }

    /// The stop: a success for one that was saved alone.
    @Test func aStopsHapticIsItsAnnouncements() {
        let phases: [RemoteStop.Phase] = [.idle, .stopping, .stopped, .failed, .unconfirmed]
        for old in phases {
            for new in phases {
                let want: OutcomeFeel? = old == new ? nil : [.stopped: .success, .failed: .error, .unconfirmed: .warning][new]
                #expect(SettingsScreen.stopFeel(from: old, to: new) == want, "\(old) \(new)")
            }
            #expect(SettingsScreen.stopFeel(from: nil, to: old) == nil && SettingsScreen.stopFeel(from: old, to: nil) == nil)
        }
    }

    // MARK: On screen

    /// What was played, in order.
    final class Played { var feels: [OutcomeFeel] = [] }

    /// A value the test changes under a screen that is up.
    @Observable final class Model<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    struct Host<Value, Screen: View>: View {
        let model: Model<Value>
        @ViewBuilder let screen: (Value) -> Screen
        var body: some View { screen(model.value) }
    }

    /// Shows `values` one after the other on one screen, and says what was
    /// played after each, the first (the screen opening) included.
    static func play<Value>(_ values: [Value], @ViewBuilder on screen: @escaping (Value) -> some View) async throws -> [[OutcomeFeel]] {
        let (played, model) = (Played(), Model(values[0]))
        let live = try LiveView(Host(model: model, screen: screen).environment(\.playFeel, { played.feels.append($0) }), size: CGSize(width: 375, height: 667))
        defer { live.close() }
        try await live.run(for: .milliseconds(200))
        var found: [[OutcomeFeel]] = [played.feels]
        for value in values.dropFirst() {
            played.feels = []
            model.value = value
            try await live.run(for: .milliseconds(200))
            found.append(played.feels)
        }
        return found
    }

    @ViewBuilder static func request(_ status: RequestStatus) -> some View {
        if let decoded = ApprovalDecodedCommand.decode(toolName: "Bash", inputPreview: #"{"command":"git status"}"#, projectLabel: "napcat") {
            PendingRequestScreen(request: ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 1), decoded: decoded,
                                 status: status, now: now, biometry: faceID, key: .paired, readOnly: false,
                                 waiting: 0, terms: Accessible.terms, allow: {}, deny: {})
        }
    }

    /// One haptic an outcome, and one each time a note comes; none as a sheet
    /// opens on a request that is finished or carries a note, none for a step
    /// and none while a note stands.
    @Test func aRequestPlaysOneAnOutcome() async throws {
        let until = Self.now.addingTimeInterval(400)
        let sent: [RequestStatus] = [.pending(until: until, note: nil), .confirming(.allow), .sending(.allow), .sent(.allow)]
        #expect(try await Self.play(sent, on: Self.request) == [[], [], [], [.success]])
        let unsure: [RequestStatus] = [.pending(until: until, note: nil), .sending(.allow), .pending(until: until, note: .unconfirmed(.allow)),
                                       .sending(.allow, afterUnconfirmed: true), .pending(until: until, note: .unconfirmed(.allow))]
        // AMENDED (#422, deliberate): again as the resend comes back to it (was:
        // nothing the second time).
        #expect(try await Self.play(unsure, on: Self.request) == [[], [], [.warning], [], [.warning]])
        let refused: RequestStatus = .pending(until: until, note: .notConfirmed), failed: RequestStatus = .pending(until: until, note: .unsent)
        let later: RequestStatus = .pending(until: until.addingTimeInterval(-60), note: .unsent)
        // AMENDED (#442, deliberate): an answer that was not saved plays an error
        // (was: a warning).
        for (note, way, feel) in [(refused, RequestStatus.confirming(.deny), OutcomeFeel.warning), (failed, .sending(.allow), .error)] {
            let steps: [RequestStatus] = [.pending(until: until, note: nil), way, note, way, note]
            #expect(try await Self.play(steps, on: Self.request) == [[], [], [feel], [], [feel]], "\(note)")
        }
        #expect(try await Self.play([.sending(.allow), failed, later, failed], on: Self.request) == [[], [.error], [], []], "while it stands")
        let notes: [RequestStatus] = [RequestNote.notConfirmed, .unsigned, .unsent, .unconfirmed(.deny)].map { .pending(until: until, note: $0) }
        for finished in [RequestStatus.sent(.allow), .answered, .expired, .withdrawn] + notes {
            #expect(try await Self.play([finished], on: Self.request) == [[]], "\(finished)")
        }
    }

    static func pairing(_ phase: PairingCeremony.Phase) -> some View {
        PairingScreen(phase: phase, camera: camera, biometry: faceID, liveCamera: false, scanned: { _ in }, scanFailed: {}, askCamera: {},
                      now: now, terms: Accessible.terms, confirm: {}, cancel: {}, again: {})
    }

    @Test func aPairingPlaysOneAtItsEnd() async throws {
        let phases = try Self.phases()
        let (waiting, paired) = (phases[4], phases[5])
        #expect(try await Self.play([.scanning, .confirming, .saving, waiting, paired], on: Self.pairing) == [[], [], [], [], [.success]])
        #expect(try await Self.play([.scanning, .confirming, .failed(.unconfirmed)], on: Self.pairing) == [[], [], [.warning]])
        #expect(try await Self.play([.scanning, .confirming, .saving, .failed(.unsent)], on: Self.pairing) == [[], [], [], [.error]])
        #expect(try await Self.play([.scanning, .cancelled], on: Self.pairing) == [[], []], "closed before anything was scanned")
        #expect(try await Self.play([waiting, .expired], on: Self.pairing) == [[], []])
        for finished in [paired, .refused, .expired, .cancelled, .failed(.unsent)] {
            #expect(try await Self.play([finished], on: Self.pairing) == [[]], "\(finished)")
        }
    }

    static func replies(_ cards: [ReplyCard]) -> some View {
        ReplyScreen(cards: cards, now: now, biometry: faceID, waiting: 0, terms: Accessible.terms, edit: { _, _ in }, send: { _ in })
    }

    @Test func aReplyPlaysOneAnOutcome() async throws {
        let steps: [[ReplyCard]] = [[Self.card()], [Self.card("a", .sending)], [Self.card("a", .sent)], [Self.card("a", .sent)], [Self.card("a", .none, .delivered)]]
        #expect(try await Self.play(steps, on: Self.replies) == [[], [], [.success], [], [.success]])
        let unsure: [[ReplyCard]] = [[Self.card()], [Self.card("a", .mayHaveLanded), Self.card("b", .sent)], [Self.card("a", .none, .notDelivered)]]
        #expect(try await Self.play(unsure, on: Self.replies) == [[], [.warning], [.error]])
        #expect(try await Self.play([[Self.card()], [Self.card("a", .none, .answeredAtMac)]], on: Self.replies) == [[], []])
        #expect(try await Self.play([[Self.card("a", .none, .delivered), Self.card("b", .none, .notDelivered)]], on: Self.replies) == [[]])
    }

    // MARK: One player

    /// The system's haptics are named in one file, played at one line, and
    /// asked for by the four screens that announce an outcome, once each:
    /// not by a row, a press or a sheet's opening.
    static func siteFailures(_ app: [CloudKitStructureTests.Source]) -> [String] {
        let code = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures = CloudKitStructureTests.appSiteFailures(#"\b(?:UI\w*FeedbackGenerator|sensoryFeedback|CoreHaptics|CHHaptic\w*|AudioServicesPlay\w*)\b"#, in: code,
                                                              allowed: CloudKitStructureTests.appSites(["Screen/OutcomeFeel.swift": [
                                                                  "let type: UINotificationFeedbackGenerator.FeedbackType = switch feel {": 1,
                                                                  "UINotificationFeedbackGenerator().notificationOccurred(type)": 1]]),
                                                              rule: "one place plays a haptic")
        failures += CloudKitStructureTests.appSiteFailures(#"\boutcomeFeel\b"#, in: code, allowed: CloudKitStructureTests.appSites([
            "Screen/OutcomeFeel.swift": ["func outcomeFeel<Value: Equatable>(of value: Value, _ feel: @escaping (_ old: Value, _ new: Value) -> OutcomeFeel?) -> some View {": 1],
            // AMENDED (#453, deliberate): told where the pairing stands, as the
            // announcement is (was: the two states and the time).
            "Screen/PendingRequestScreen.swift": [".outcomeFeel(of: status) { Self.feel(from: $0, to: $1, at: now, key: key) }": 1],
            "Screen/PairingScreen.swift": [".outcomeFeel(of: phase) { Self.feel(from: $0, to: $1, camera: camera, biometry: biometry) }": 1],
            "Screen/ReplyScreen.swift": [".outcomeFeel(of: cards) { Self.feel(from: $0, to: $1) }": 1],
            "Settings/SettingsScreen.swift": [".outcomeFeel(of: stop?.phase) { Self.stopFeel(from: $0, to: $1) }": 1],
        ]), rule: "each screen that announces an outcome asks for its haptic, once")
        return failures
    }

    @Test func onePlaceAsksForTheSystemsHaptics() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.siteFailures(app).isEmpty, "\(Self.siteFailures(app))")
        for plant in ["let spare = UIImpactFeedbackGenerator()", "func spare(v: some View) -> some View { v.sensoryFeedback(.success, trigger: 1) }"] {
            let file = "\(CloudKitStructureTests.appDir)/Screen/RequestButtonStyle.swift"
            #expect(!Self.siteFailures(app.map { $0.path == file ? ($0.path, $0.text + "\n" + plant) : $0 }).isEmpty, "\(plant)")
        }
    }
}
