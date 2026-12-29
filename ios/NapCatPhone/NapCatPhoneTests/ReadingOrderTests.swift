import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// What VoiceOver reads of a prompt's page, in its order, on a screen that is
/// up (#442): the card, then every line that is a warning or an error, then the
/// answers, then the rest. The order on the screen is another, and stays.
@MainActor @Suite(.serialized) struct ReadingOrderTests {
    static let soon: Date = AnswerPlacesTests.now.addingTimeInterval(30)

    /// The page's own words in VoiceOver's order, the card's by its beginning.
    static func order(_ shown: AnswerPlacesTests.Shown) async throws -> (words: [String], tops: [String: CGFloat]) {
        let (live, _) = try await AnswerPlacesTests.open(shown, 375, .large)
        defer { live.close() }
        let words: [String] = Accessible.words(live.window)
        let tops: [String: CGFloat] = Dictionary(words.compactMap { word in Accessible.frame(of: word, in: live.window).map { (word, $0.minY) } }) { first, _ in first }
        return (words, tops)
    }

    static let card = "Bash permission prompt, project napcat"
    static let changed: String = PendingRequestScreen.enrollmentChanged(.faceID).spoken
    static let answers: [String] = [AnswerPlacesTests.allowTitle, AnswerPlacesTests.denyTitle]

    /// Whether `words` are `expected`, the card by how it begins.
    static func reads(_ words: [String], _ expected: [String]) -> Bool {
        words.count == expected.count && zip(words, expected).allSatisfy { $1 == card ? $0.hasPrefix($1) : $0 == $1 }
    }

    /// In the last minute, with the enrolled biometrics changed and a note:
    /// each warning and each error is read after the card and before Allow, in
    /// the order they are drawn; what is plain after Deny.
    @Test func whatWarnsIsReadBeforeTheAnswers() async throws {
        try await Accessible.on {
            let last = "Warning: Pending — expires in under a minute"
            let waits: PhoneLine = try #require(PendingRequestScreen.moreWaiting(2))
            let notes: [(RequestNote?, [String])] = [
                (nil, []), (.notConfirmed, [AnswerLineTests.unverified.spoken]), (.unsent, [AnswerLineTests.unsent.spoken])]
            for (note, said) in notes {
                let status: RequestStatus = .pending(until: Self.soon, note: note)
                let (words, tops) = try await Self.order(.init(status: status, key: .enrollmentChanged, waiting: 2))
                let expected: [String] = [Self.card] + said + [last, Self.changed] + Self.answers + [waits.spoken, PendingRequestScreen.footnoteText(status)]
                #expect(Self.reads(words, expected), "\(words)")
                // On the screen they stand under the answers, as before.
                let deny: CGFloat = try #require(tops[AnswerPlacesTests.denyTitle])
                for line in said + [last, Self.changed] { #expect(try #require(tops[line]) > deny, "\(line)") }
            }
        }
    }

    /// With nothing to warn of, the page is read as it is drawn: the state
    /// after Deny.
    @Test func aPlainStateIsReadAfterTheAnswers() async throws {
        try await Accessible.on {
            let shown = AnswerPlacesTests.Shown()
            let (words, _) = try await Self.order(shown)
            let expected: [String] = [Self.card] + Self.answers + ["Pending — expires in 9 min", PendingRequestScreen.footnoteText(shown.status)]
            #expect(Self.reads(words, expected), "\(words)")
        }
    }

    /// A page with no answer: why not is read right after the card, before a
    /// state that is plain.
    @Test func whyThereAreNoAnswersIsReadAfterTheCard() async throws {
        try await Accessible.on {
            let (words, _) = try await Self.order(.init(key: .unpaired(.neverPaired)))
            let why: String = PendingRequestScreen.unpaired(.neverPaired, .faceID).spoken
            #expect(words.count > 2 && words[0].hasPrefix(Self.card) && words[1] == why, "\(words)")
        }
    }

    @Test func aLinesPlaceFollowsItsSeverity() {
        let priorities: [Double] = PhoneSeverity.allCases.map { PendingRequestScreen.readingPriority(PhoneLine(text: "x", severity: $0)) }
        #expect(PhoneSeverity.allCases == [.nominal, .info, .warning, .error] && priorities == [0, 0, 1, 1])
        #expect(PendingRequestScreen.cardPriority > 1)
    }
}
