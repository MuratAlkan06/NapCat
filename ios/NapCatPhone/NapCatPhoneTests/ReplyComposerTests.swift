import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// F4.1 replies on the phone (#362): the draft. One bytes value, the draft's
/// exact UTF-8, judged by the wire's reply rule and nothing else: the
/// composer's verdict is the wire's for every text of the twin tables, and
/// nothing is trimmed, filtered or repaired.
@Suite struct ReplyComposerTests {
    /// Every text the twin tables hold as text: each table row's code points
    /// between letters, the leading rule's rows, the other white space, the
    /// variation selector's rows, the composed forms and the ordinary
    /// replies.
    static func tableTexts() -> [String] {
        var texts: [String] = []
        func scalarText(_ values: [UInt32]) -> String? {
            var scalars = String.UnicodeScalarView()
            for value in values {
                guard let scalar = Unicode.Scalar(value) else { return nil }
                scalars.append(scalar)
            }
            return String(scalars)
        }
        for row in ReplyTextPolicyTests.rows {
            for value in [row.first, row.first + (row.last - row.first) / 2, row.last, row.first > 0 ? row.first - 1 : row.first, row.last + 1] {
                if let text = scalarText([0x61, value, 0x62]) { texts.append(text) }
            }
        }
        for row in ReplyTextPolicyTests.leadRows { texts += row.accepted + row.refused }
        texts += ["\t/clear", "\r/clear", "\u{0B}/x", "\u{0C}/x", "\u{85}/x", "\u{A0}/x", "\u{1680}/x", "\u{2003}/x", "\u{200B}/x", "\u{2028}/x",
                  "\u{2029}/x", "\u{205F}/x", "\u{3000}/x", "\u{FEFF}/x", "/\u{200B}x"]
        texts += ["\u{00E9}\u{FE0F}", "\u{2764}\u{FE0F}", "\u{1F44D}\u{FE0F}", "a\u{FE0F}", "\u{FE0F}", "1\u{FE0F}", "#\u{FE0F}\u{20E3}",
                  "\u{2764}\u{FE0F}\u{FE0F}", "x\u{00A0}\u{FE0F}", "\u{E000}\u{FE0F}", "a\u{E0041}b", "a\u{1FB00}b", "a\u{1F44D}b"]
        texts += ["caf\u{E9}", "cafe\u{301}", "\u{C5}ngstr\u{F6}m", "\u{AC00}", "\u{1100}\u{1161}"]
        texts += ["Run the tests again, please.", "yes", "No \u{2014} use the other branch.", "Merci \u{1F44D}", "Line one\nLine two",
                  "x = 1; y = 2", "100% sure", "Ship it \u{1F680}\u{1F389}", String(repeating: "a", count: 2_000),
                  String(repeating: "a", count: 2_001), String(repeating: "a\n", count: 39) + "a", String(repeating: "a\n", count: 40) + "a",
                  String(repeating: "\u{1F44D}", count: 2_001), "", " ", "\n"]
        return texts
    }

    /// The composer's verdict is the wire's, for every text of the twin
    /// tables, over exactly the text's UTF-8.
    @Test func theVerdictIsTheWiresForEveryTableText() {
        let texts = Self.tableTexts()
        #expect(texts.count > 150, "vacuity: \(texts.count) texts")
        var refused = 0
        for text in texts {
            var composer = ReplyComposer()
            composer.edit(text)
            let bytes: [UInt8] = Array(text.utf8)
            #expect(composer.bytes == bytes, "\(text.debugDescription): the bytes as typed")
            #expect(composer.text == text, "\(text.debugDescription): drawn as typed")
            let wire: ReplyTextPolicy.Refusal? = ReplyTextPolicy.replyRefusal(bytes)
            #expect(composer.canSend == (wire == nil), "\(text.debugDescription)")
            if wire != nil { refused += 1 }
        }
        #expect(refused > 60, "vacuity: \(refused) refused")
    }

    /// The verdict's words follow the wire's refusal, class for class.
    @Test func theVerdictNamesTheRefusal() {
        let rows: [(String, ReplyComposer.Verdict)] = [
            ("yes", .ready), ("", .empty), (" \n ", .empty), (String(repeating: "a", count: 2_001), .tooLong),
            (String(repeating: "a\n", count: 40) + "a", .tooLong), (String(repeating: "\u{1F44D}", count: 2_049), .tooLong),
            ("a\u{200B}b", .refusedCharacter), ("a\tb", .refusedCharacter), ("/clear", .leadingSymbol), (" !ls", .leadingSymbol),
            ("#x", .leadingSymbol), ("&x", .leadingSymbol),
        ]
        for (text, verdict) in rows {
            var composer = ReplyComposer()
            composer.edit(text)
            #expect(composer.verdict == verdict, "\(text.debugDescription)")
        }
    }

    /// Nothing is trimmed, filtered or repaired: what is typed is what is
    /// judged, drawn and sent.
    @Test func nothingIsTrimmedOrRepaired() {
        var composer = ReplyComposer()
        for text in ["  yes  ", "yes\n", "\nyes", "caf\u{E9}", "cafe\u{301}", "a\u{200B}b"] {
            composer.edit(text)
            #expect(composer.bytes == Array(text.utf8) && composer.text == text, "\(text.debugDescription)")
        }
    }

    /// Frozen, the draft keeps its bytes whatever is typed.
    @Test func aFrozenDraftKeepsItsBytes() {
        var composer = ReplyComposer()
        composer.edit("yes")
        composer.freeze()
        composer.edit("no")
        #expect(composer.bytes == Array("yes".utf8) && composer.isFrozen && composer.canSend)
    }
}

/// F4.1 replies on the phone (#362): the board. It draws and answers from
/// verified values alone, checks when claims arrive, as the app becomes
/// active and right before a signature, drops what it verified as the app
/// enters the background, and sends with one match, one signature and one
/// create-only write. Software keys, memory and fakes only.
@MainActor
@Suite struct ReplyBoardTests {
    /// Hands the board what it is told, each read counted.
    final class Source: ReplySource, @unchecked Sendable {
        private let lock = NSLock()
        private var claims: ReplyClaims?
        private var count = 0

        init(_ claims: ReplyClaims?) {
            self.claims = claims
        }

        func set(_ claims: ReplyClaims?) {
            lock.withLock { self.claims = claims }
        }

        var reads: Int {
            lock.withLock { count }
        }

        func read() async -> ReplyClaims? {
            lock.withLock {
                count += 1
                return claims
            }
        }
    }

    /// Keeps what it is handed and answers as told.
    actor Writer: ReplyWriter {
        private(set) var written: [SignedReply] = []
        private var outcomes: [ReplyWriteOutcome]

        init(_ outcomes: [ReplyWriteOutcome] = [.saved]) {
            self.outcomes = outcomes
        }

        func write(_ reply: SignedReply) async -> ReplyWriteOutcome {
            written.append(reply)
            return outcomes.count > 1 ? outcomes.removeFirst() : outcomes.first ?? .saved
        }
    }

    /// Every log line, kept.
    final class Lines {
        var all: [(ReplyLog.Code, Int)] = []
    }

    static func board(_ world: ReplyWorld, gate: (any BiometricGate)? = nil, source: (any ReplySource)? = nil,
                      writer: (any ReplyWriter)? = nil, lines: Lines? = nil) -> ReplyBoard {
        ReplyBoard(mac: world.mac, keyring: world.keys.keyring, biometrics: gate ?? ScriptedBiometricGate(),
                   source: source ?? Source(ReplyClaims(offers: [], statuses: [])), writer: writer ?? Writer(),
                   clock: { world.clock.now }, log: { code, count in lines?.all.append((code, count)) })
    }

    static let text = "Run the tests again, please."

    // MARK: Drawing

    /// A verified offer is drawn, with a draft; a claim that does not check
    /// is not; a status for a slot with no verified offer shows nothing.
    @Test func onlyAVerifiedOfferIsDrawn() async throws {
        let world = try ReplyWorld()
        let good = try world.offer()
        let forged = try world.offer(slot: ReplyWorld.otherSlot, signer: P256.Signing.PrivateKey())
        let source = Source(ReplyClaims(offers: [good, forged], statuses: [try world.status(.withdrawn, slot: ReplyWorld.otherSlot)]))
        let board = Self.board(world, source: source)
        await board.refresh()
        let cards = board.cards(at: world.clock.now)
        #expect(cards.count == 1 && cards.first?.slot == ReplyWorld.slot)
        #expect(cards.first?.offer == (try world.verified(good)) && cards.first?.composer != nil && cards.first?.status == nil)
        #expect(board.held[ReplyWorld.otherSlot]?.offer == nil && board.held[ReplyWorld.otherSlot]?.status == nil)
    }

    /// At `expires` on the phone's clock the offer and its draft go; a send
    /// after it signs and writes nothing.
    @Test func theDraftGoesAtExpires() async throws {
        let world = try ReplyWorld()
        let gate = ScriptedBiometricGate()
        let writer = Writer()
        let board = Self.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: writer)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        let end = Date(timeIntervalSince1970: TimeInterval(ReplyWorld.expires))
        #expect(board.cards(at: end.addingTimeInterval(-1)).first?.composer != nil)
        #expect(board.cards(at: end).isEmpty, "nothing is drawn from its expires on")
        world.clock.set(end)
        await board.send(ReplyWorld.slot)
        let written = await writer.written
        #expect(gate.requests.isEmpty && world.keys.enclave.signed.isEmpty && written.isEmpty)
    }

    /// The age is read from the signed `minted`.
    @Test func theAgeComesFromMinted() throws {
        #expect(ReplyScreen.ageLine(minted: Date(timeIntervalSince1970: 1_000), now: Date(timeIntervalSince1970: 1_030)) == "Idle — offered just now")
        #expect(ReplyScreen.ageLine(minted: Date(timeIntervalSince1970: 1_000), now: Date(timeIntervalSince1970: 1_180)) == "Idle — offered 3 min ago")
    }

    // MARK: When the checks run

    /// The checks run as claims arrive and each time the app becomes active
    /// (a read); each run replaces what was held, nil included. Entering the
    /// background drops every verified value.
    @Test func eachRunReplacesWhatWasHeld() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: [try world.status(.withdrawn)]))
        let board = Self.board(world, source: source)
        await board.refresh()
        #expect(board.held[ReplyWorld.slot]?.offer != nil && board.held[ReplyWorld.slot]?.status != nil)
        board.enteredBackground()
        #expect(board.held[ReplyWorld.slot]?.offer == nil && board.held[ReplyWorld.slot]?.status == nil)
        #expect(board.cards(at: world.clock.now).isEmpty)
        await board.refresh()
        #expect(board.held[ReplyWorld.slot]?.offer != nil, "active again: checked again")
        // A re-pair: the next run finds nothing verified.
        let next = try #require(PinnedMacKey(x963: Array(P256.Signing.PrivateKey().publicKey.x963Representation)))
        _ = try #require(world.keys.keyring.makeProvisional(pinning: next))
        #expect(world.keys.keyring.commitProvisional(pinning: next))
        await board.refresh()
        #expect(board.held[ReplyWorld.slot]?.offer == nil && board.held[ReplyWorld.slot]?.status == nil)
        #expect(board.cards(at: world.clock.now).isEmpty && source.reads == 3)
    }

    /// A failed read changes no claim, and still checks every one held.
    @Test func aFailedReadStillChecks() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let board = Self.board(world, source: source)
        await board.refresh()
        source.set(nil)
        board.enteredBackground()
        await board.refresh()
        #expect(board.held[ReplyWorld.slot]?.offer != nil)
    }

    /// A slot's claim is never replaced, and its first status is kept.
    @Test func aSlotsClaimIsNeverReplaced() async throws {
        let world = try ReplyWorld()
        let first = try world.offer()
        let board = Self.board(world)
        board.receive(ReplyClaims(offers: [first], statuses: []))
        let other = try world.offer(context: Array("Other words.".utf8))
        board.receive(ReplyClaims(offers: [other], statuses: [try world.status(.expired), try world.status(.withdrawn)]))
        #expect(board.held[ReplyWorld.slot]?.claim == first)
        #expect(board.held[ReplyWorld.slot]?.status?.code == .expired)
    }

    // MARK: Sending

    /// One send: one match asked for, in fixed words; the check run again
    /// right before the signature; one signature, over the draft's bytes;
    /// one create-only write; the match spent; the sent digest kept.
    @Test func oneSendIsOneMatchOneSignatureOneWrite() async throws {
        let world = try ReplyWorld()
        let gate = ScriptedBiometricGate()
        let writer = Writer()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let board = Self.board(world, gate: gate, source: source, writer: writer)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        let card = try #require(board.cards(at: world.clock.now).first)
        #expect(card.canSend)
        await board.send(ReplyWorld.slot)
        #expect(gate.requests == [ReplyBoard.reason])
        #expect(world.keys.enclave.signed.count == 1)
        let written = await writer.written
        #expect(written.count == 1)
        let reply = try #require(written.first)
        #expect(reply.text == Array(Self.text.utf8) && reply.slot == ReplyWorld.slot)
        #expect(reply.textDigest == Array(SHA256.hash(data: Array(Self.text.utf8))))
        let offer = try world.verified(try world.offer())
        let message = try #require(ReplySigner.message(textDigest: reply.textDigest, for: offer, decided: reply.decided))
        #expect(SignatureCheck.verifies(reply.signature, over: message, by: world.phoneKey))
        #expect(gate.matches.count == 1 && gate.matches.allSatisfy { !$0.isValid }, "the match is spent")
        #expect(board.held[ReplyWorld.slot]?.write == .sent && board.held[ReplyWorld.slot]?.sent == reply.textDigest)
        #expect(board.cards(at: world.clock.now).first?.composer == nil, "sent: no draft")
        await board.send(ReplyWorld.slot)
        let again = await writer.written
        #expect(gate.requests.count == 1 && again.count == 1, "sent once")
    }

    /// Send is off while the rule refuses the draft: no match is asked for,
    /// nothing is signed or written.
    @Test func aRefusedDraftSendsNothing() async throws {
        let world = try ReplyWorld()
        let gate = ScriptedBiometricGate()
        let writer = Writer()
        let board = Self.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: writer)
        await board.refresh()
        for text in ["", "/clear", "a\u{200B}b", String(repeating: "a", count: 2_001)] {
            board.edit(ReplyWorld.slot, text: text)
            #expect(board.cards(at: world.clock.now).first?.canSend == false, "\(text.prefix(10).debugDescription)")
            await board.send(ReplyWorld.slot)
        }
        let written = await writer.written
        #expect(gate.requests.isEmpty && world.keys.enclave.signed.isEmpty && written.isEmpty)
    }

    /// While the match is asked for, a re-pair, the window's end, a status,
    /// a changed draft or a dropped verdict: the check before the signature
    /// sees it, nothing is signed or written, and the match is spent.
    @Test func theCheckBeforeTheSignatureSeesEveryChange() async throws {
        let changes: [(String, @MainActor (ReplyWorld, ReplyBoard) throws -> Void)] = [
            ("a re-pair", { world, _ in
                let next = try #require(PinnedMacKey(x963: Array(P256.Signing.PrivateKey().publicKey.x963Representation)))
                _ = try #require(world.keys.keyring.makeProvisional(pinning: next))
                #expect(world.keys.keyring.commitProvisional(pinning: next))
            }),
            ("the window's end", { world, _ in world.clock.set(Date(timeIntervalSince1970: TimeInterval(ReplyWorld.expires))) }),
            ("a status", { world, board in board.receive(ReplyClaims(offers: [], statuses: [try world.status(.answeredAtMac)])) }),
            ("a changed draft", { _, board in board.edit(ReplyWorld.slot, text: "Something else.") }),
            ("the pairing gone", { world, _ in _ = world.keys.store.delete(.committed) }),
        ]
        for (name, change) in changes {
            let world = try ReplyWorld()
            let gate = ScriptedBiometricGate()
            let writer = Writer()
            let board = Self.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: writer)
            await board.refresh()
            board.edit(ReplyWorld.slot, text: Self.text)
            var failure: (any Error)?
            gate.during = {
                do { try change(world, board) } catch { failure = error }
            }
            await board.send(ReplyWorld.slot)
            #expect(failure == nil, "\(name): \(String(describing: failure))")
            #expect(world.keys.enclave.signed.isEmpty, "\(name): nothing signed")
            let written = await writer.written
            #expect(written.isEmpty, "\(name): nothing written")
            #expect(gate.matches.count == 1 && gate.matches.allSatisfy { !$0.isValid }, "\(name): the match is spent")
            #expect(board.held[ReplyWorld.slot]?.write != .sent, "\(name)")
        }
    }

    /// The match not given: nothing signed or written.
    @Test func noMatchSendsNothing() async throws {
        let world = try ReplyWorld()
        let gate = ScriptedBiometricGate(confirms: false)
        let writer = Writer()
        let board = Self.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: writer)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        await board.send(ReplyWorld.slot)
        let written = await writer.written
        #expect(gate.requests.count == 1 && world.keys.enclave.signed.isEmpty && written.isEmpty)
        #expect(board.held[ReplyWorld.slot]?.write == .notConfirmed)
    }

    /// Not confirmed, or the name taken: the draft is frozen, and only the
    /// same bytes go again, with a new match and a new signature. Failed:
    /// the draft is free, unless a send may have landed already.
    @Test func aSendThatMayHaveLandedFreezesTheDraft() async throws {
        for first in [ReplyWriteOutcome.unconfirmed, .taken] {
            let world = try ReplyWorld()
            let gate = ScriptedBiometricGate()
            let writer = Writer([first, .failed, .saved])
            let board = Self.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: writer)
            await board.refresh()
            board.edit(ReplyWorld.slot, text: Self.text)
            await board.send(ReplyWorld.slot)
            #expect(board.held[ReplyWorld.slot]?.write == .mayHaveLanded, "\(first)")
            board.edit(ReplyWorld.slot, text: "Something else.")
            #expect(board.held[ReplyWorld.slot]?.composer.bytes == Array(Self.text.utf8), "\(first): frozen")
            await board.send(ReplyWorld.slot)
            #expect(board.held[ReplyWorld.slot]?.write == .unsent, "\(first): failed")
            board.edit(ReplyWorld.slot, text: "Something else.")
            #expect(board.held[ReplyWorld.slot]?.composer.bytes == Array(Self.text.utf8), "\(first): still frozen after a failure")
            await board.send(ReplyWorld.slot)
            let written = await writer.written
            #expect(written.count == 3 && Set(written.map(\.text)) == [Array(Self.text.utf8)], "\(first): the same bytes each time")
            #expect(gate.matches.count == 3 && gate.matches.allSatisfy { !$0.isValid }, "\(first): a match each, each spent")
            #expect(world.keys.enclave.signed.count == 3, "\(first): signed afresh each time")
            #expect(board.held[ReplyWorld.slot]?.write == .sent)
        }
        // Failed with nothing frozen: the draft is free.
        let world = try ReplyWorld()
        let board = Self.board(world, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), writer: Writer([.failed]))
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        await board.send(ReplyWorld.slot)
        board.edit(ReplyWorld.slot, text: "Something else.")
        #expect(board.held[ReplyWorld.slot]?.composer.bytes == Array("Something else.".utf8))
        #expect(board.held[ReplyWorld.slot]?.sent == nil, "nothing was saved")
    }

    // MARK: Statuses

    /// Delivered shows only for a verified `delivered` status carrying the
    /// digest of what this phone sent for the slot; a status arriving ends
    /// the draft.
    @Test func deliveredNeedsTheSentDigest() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let board = Self.board(world, source: source)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        await board.send(ReplyWorld.slot)
        let sent = try #require(board.held[ReplyWorld.slot]?.sent)
        source.set(ReplyClaims(offers: [try world.offer()], statuses: [try world.status(.delivered, reply: sent)]))
        await board.refresh()
        #expect(board.cards(at: world.clock.now).first?.status == .delivered)
        let other = try ReplyWorld()
        let otherSource = Source(ReplyClaims(offers: [try other.offer()], statuses: []))
        let otherBoard = Self.board(other, source: otherSource)
        await otherBoard.refresh()
        otherBoard.edit(ReplyWorld.slot, text: "Draft.")
        otherSource.set(ReplyClaims(offers: [], statuses: [try other.status(.delivered, reply: [UInt8](repeating: 9, count: 32))]))
        await otherBoard.refresh()
        let card = try #require(otherBoard.cards(at: other.clock.now).first)
        #expect(card.status == .ended && card.composer == nil, "another digest ends the slot, never Delivered")
    }

    /// A status naming a reply this phone did not send ends the slot: its
    /// word alone, never Delivered and never this phone's own Sent.
    @Test func anotherDigestShowsTheSlotAsEndedNeverSent() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let board = Self.board(world, source: source)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        await board.send(ReplyWorld.slot)
        #expect(board.cards(at: world.clock.now).first?.write == .sent, "sent, before any status")
        source.set(ReplyClaims(offers: [], statuses: [try world.status(.delivered, reply: [UInt8](repeating: 9, count: 32))]))
        await board.refresh()
        let card = try #require(board.cards(at: world.clock.now).first)
        #expect(card.status == .ended && card.write == .none && card.composer == nil)
        #expect(ReplyScreen.writeLine(card.write) == nil, "no Sent line beside the word")
    }

    // MARK: The log

    /// Every log line is a closed code and a count: no text, context, label,
    /// digest or signature reaches it, whatever the board did.
    @Test func theLogCarriesClosedCodesAndCountsAlone() async throws {
        let world = try ReplyWorld()
        let lines = Lines()
        let secretContext: [UInt8] = Array("Context words here".utf8)
        let source = Source(ReplyClaims(offers: [try world.offer(context: secretContext),
                                                 try world.offer(slot: ReplyWorld.otherSlot, label: Array("a/b".utf8))],
                                        statuses: [try world.status(.withdrawn, slot: ReplyWorld.otherSlot)]))
        let board = Self.board(world, gate: ScriptedBiometricGate(), source: source, writer: Writer([.unconfirmed]), lines: lines)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        await board.send(ReplyWorld.slot)
        board.enteredBackground()
        #expect(lines.all.count >= 4, "vacuity: \(lines.all.count) lines")
        let codes: Set<String> = Set(ReplyLog.Code.allCases.map(\.rawValue))
        for (code, count) in lines.all {
            #expect(codes.contains(code.rawValue) && count >= 0 && count < 1_000)
        }
        #expect(lines.all.contains { $0.0 == .offerLabel } && lines.all.contains { $0.0 == .unconfirmed })
        let sent = try #require(board.held[ReplyWorld.slot]?.sent)
        let rendered: String = lines.all.map { "\($0.0.rawValue) \($0.1)" }.joined(separator: "\n")
        for secret in ["Context", "Run the tests", "a/b", sent.prefix(4).map { String(format: "%02x", $0) }.joined()] {
            #expect(!rendered.contains(secret), "'\(secret)' logged")
        }
    }
}
