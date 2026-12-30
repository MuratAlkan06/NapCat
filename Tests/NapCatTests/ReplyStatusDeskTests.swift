// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// The software enclave with a step run inside each signature, before it is
/// made.
struct InterruptedMacEnclave: MacEnclave {
    let inner: SoftwareMacEnclave
    let onSign: @Sendable () -> Void

    func makeKey() -> MacKeyBlock? { nil }

    func restore(_ block: MacKeyBlock) -> RestoredMacKey? {
        guard let key = inner.restore(block) else { return nil }
        return RestoredMacKey(publicKey: key.publicKey) { [onSign] message in
            onSign()
            return key.sign(message)
        }
    }
}

/// F4 replies: the status desk (#388), over a paired slot in memory, a
/// software enclave, a held database and clocks the tests move: when a
/// status is written, held or dropped, that it is signed once and submitted
/// again unchanged, and that an end that asks for no status leaves none.
/// Nothing is sent and nothing is stored.
@Suite struct ReplyStatusDeskTests {
    typealias Table = ReplySlotTableTests
    typealias Fixtures = ReplyFixtures

    static let slot = ReplySlotID(hex: "0123456789abcdeffedcba9876543210")!
    static let expires = 1_800_000_600
    static let digest = [UInt8](repeating: 0x44, count: 32)

    final class World: @unchecked Sendable {
        let queue = DispatchQueue(label: "reply-status-desk-tests")
        let time: ReplyFlowTime
        let database = HeldReplyDatabase()
        let pairing: MacSignerTests.World
        private let count = LockedCount()
        private let handed = ApprovalsInbox<(MacSignerRefusal, Bool)>()
        private let lines = ApprovalsInbox<(ReplySlotID, ReplyStatusLine)>()
        private(set) var desk: ReplyStatusDesk!

        /// `onSign`: run inside each signature, with the count's raise.
        init(paired: Bool = true, onSign: (@Sendable (_ raise: @Sendable () -> Void) -> Void)? = nil) throws {
            let pairing = paired ? try MacSignerTests.paired() : MacSignerTests.World()
            let time = ReplyFlowTime(queue: queue)
            let count = count
            let handed = handed
            let lines = lines
            let key = DispatchSpecificKey<Bool>()
            queue.setSpecific(key: key, value: true)
            self.pairing = pairing
            self.time = time
            let enclave: any MacEnclave = if let onSign {
                InterruptedMacEnclave(inner: pairing.enclave) { onSign { count.raise() } }
            } else {
                pairing.enclave
            }
            desk = ReplyStatusDesk(signer: MacSigner(keys: pairing.keys, enclave: enclave, audit: { _ in }),
                                   writer: ReplyRecordWriter(database: database), queue: queue, clock: { time.reading },
                                   after: { time.after($0, $1) }, noStatusCount: { count.value },
                                   refused: { handed.put(($0, DispatchQueue.getSpecific(key: key) == true)) },
                                   audit: { lines.put(($0, $1)) })
        }

        /// An end that asks for no status: the count alone moves.
        func raise() { count.raise() }
        var refusals: [MacSignerRefusal] { handed.all.map(\.0) }
        var refusalsCameOnTheQueue: Bool { handed.all.allSatisfy(\.1) }
        var codes: [ReplyStatusLine] { lines.all.map(\.1) }
        /// How often the enclave was asked for a signature.
        var signatures: Int { pairing.enclave.signCount }

        func on(_ step: (ReplyStatusDesk) -> Void) { queue.sync { step(desk) } }

        /// The slot opened, its offer submitted and, unless nil, its save's
        /// return.
        func open(_ slot: ReplySlotID = ReplyStatusDeskTests.slot, saved: ReplyRecordSave? = .saved) {
            on { desk in
                desk.opened(slot, expires: ReplyStatusDeskTests.expires, noStatusCount: count.value)
                desk.submitted(slot)
                if let saved { desk.saved(slot, saved) }
            }
        }

        func end(_ slot: ReplySlotID = ReplyStatusDeskTests.slot, _ code: ReplyStatusCode = .withdrawn, reply: [UInt8] = []) {
            on { $0.status(slot, code, reply: reply) }
        }

        /// Every status record submitted, in order.
        var written: [CKRecord] { database.submitted.compactMap { $0.recordsToSave?.first } }

        /// CloudKit's part on the `index`th submit, then every step it led to.
        func answer(_ index: Int, _ steps: [ModifyOperationScript.Step]) {
            ModifyOperationScript(steps).run(on: database.submitted[index])
            queue.sync {}
        }

        func confirm(_ index: Int) { answer(index, [.saved(0), .batchSucceeded]) }
        /// AMENDED (#454, deliberate): nothing saved is played by a refusal.
        func fail(_ index: Int) { answer(index, [.batchFailed(ModifyOperationScript.ck(.quotaExceeded))]) }
        func answerTaken(_ index: Int) {
            answer(index, [.saveFailed(0, ModifyOperationScript.ck(.serverRecordChanged)), .batchFailed(ModifyOperationScript.ck(.partialFailure))])
        }
    }

    final class LockedCount: @unchecked Sendable {
        private let lock = NSLock()
        private var held = 7
        var value: Int { lock.lock(); defer { lock.unlock() }; return held }
        func raise() { lock.lock(); held += 1; lock.unlock() }
    }

    static func code(_ record: CKRecord) -> String? { record.encryptedValues["code"] }
    static func signature(_ record: CKRecord) -> Data? { record.encryptedValues["signature"] }
    static func reply(_ record: CKRecord) -> Data? { record.encryptedValues["reply"] }

    // MARK: Written

    /// A status of a slot whose offer was saved, or not confirmed, is signed
    /// once and written once, under the slot's status name: the code, the
    /// digest exactly as handed over, and the time of the hand-over.
    @Test func aStatusIsWrittenForAnOfferThatMayStand() throws {
        for save in [ReplyRecordSave.saved, .unconfirmed] {
            let world = try World()
            world.open(saved: save)
            world.time.advance(.seconds(42))
            world.end(reply: Self.digest)
            let record = try #require(world.written.first, "\(save)")
            #expect(world.written.count == 1 && world.signatures == 1, "\(save)")
            #expect(record.recordType == "ReplyStatus" && record.recordID.recordName == Self.slot.hex + "-status", "\(record.recordType)")
            #expect(Self.code(record) == "withdrawn" && Self.reply(record) == Data(Self.digest))
            #expect(record["time"] as? Date == Date(timeIntervalSince1970: 1_800_000_042))
            #expect(CloudKitReplyRecords.isWhole(record, .status) && world.database.submitted[0].recordIDsToDelete?.isEmpty ?? true)
            world.confirm(0)
            world.time.advance(.seconds(10_000))
            #expect(world.written.count == 1 && world.signatures == 1 && world.codes == [.saved], "\(save)")
            #expect(world.refusals.isEmpty)
        }
    }

    /// Each of the table's codes is the wire's of the same name, and is
    /// written with the digest the table hands with it: none for a slot
    /// that ended open.
    @Test func everyCodeIsTheWiresOwn() throws {
        #expect(ReplyStatusCode.allCases.map { ReplyStatusDesk.wireCode($0).token } == ReplyStatusCode.allCases.map(\.rawValue))
        #expect(ReplyWire.StatusCode.allCases.count == ReplyStatusCode.allCases.count)
        for code in ReplyStatusCode.allCases {
            for reply in [[], Self.digest] where ReplyStatusDesk.wireCode(code).allowsReply(byteCount: reply.count) {
                let world = try World()
                world.open()
                world.end(Self.slot, code, reply: reply)
                let record = try #require(world.written.first, "\(code)")
                #expect(Self.code(record) == code.rawValue, "\(code)")
                #expect(Self.reply(record) == (reply.isEmpty ? nil : Data(reply)), "\(code): the digest as handed over")
            }
        }
    }

    /// One status for one slot: a second one, before or after the first is
    /// saved, is nothing; so is one for a slot never opened. Two slots'
    /// statuses are each their own.
    @Test func aSlotTakesOneStatus() throws {
        let world = try World()
        let other = ReplySlotID(hex: "00000000000000000000000000000abc")!
        world.end()
        #expect(world.written.isEmpty && world.codes.isEmpty, "a slot never opened")
        world.open()
        world.open(other)
        world.end(Self.slot, .expired)
        world.end(Self.slot, .withdrawn)
        world.confirm(0)
        world.end(Self.slot, .withdrawn)
        world.open()
        world.end(Self.slot, .withdrawn)
        world.end(other, .refused)
        #expect(world.written.map(Self.code) == ["expired", "refused"])
        #expect(world.written.map(\.recordID.recordName) == [Self.slot.hex + "-status", other.hex + "-status"])
        #expect(world.signatures == 2 && world.codes == [.saved])
    }

    // MARK: Held, or dropped

    /// A status handed over while the offer's save is out is held, unsigned,
    /// with the time of its hand-over; the save's return decides: written
    /// when it is saved or not confirmed, dropped when it failed or its name
    /// was taken.
    @Test func aStatusIsHeldWhileTheSaveIsOut() throws {
        for save in [ReplyRecordSave.saved, .unconfirmed, .failed, .taken] {
            let isWritten = save == .saved || save == .unconfirmed
            let world = try World()
            world.open(saved: nil)
            world.end(Self.slot, .expired)
            #expect(world.written.isEmpty && world.signatures == 0 && world.codes.isEmpty, "\(save): held")
            world.time.advance(.seconds(20))
            world.on { $0.saved(Self.slot, save) }
            #expect(world.written.count == (isWritten ? 1 : 0) && world.signatures == (isWritten ? 1 : 0), "\(save)")
            let line: [ReplyStatusLine] = isWritten ? [] : [.noOffer]
            #expect(world.codes == line, "\(save)")
            if let record = world.written.first {
                #expect(record["time"] as? Date == Date(timeIntervalSince1970: 1_800_000_000), "\(save): the hand-over's time")
            }
            // A second return of the save changes nothing.
            world.on { $0.saved(Self.slot, .saved) }
            #expect(world.written.count == (isWritten ? 1 : 0), "\(save)")
        }
    }

    /// A status handed over after a save that failed or found its name
    /// taken, or for an offer never submitted, is dropped, unsigned.
    @Test func aStatusOfNoOfferIsDropped() throws {
        for save in [ReplyRecordSave.failed, .taken] {
            let world = try World()
            world.open(saved: save)
            world.end()
            #expect(world.written.isEmpty && world.signatures == 0 && world.codes == [.noOffer], "\(save)")
        }
        let unsent = try World()
        unsent.on { desk in
            desk.opened(Self.slot, expires: Self.expires, noStatusCount: 7)
            desk.saved(Self.slot, .saved)
            desk.status(Self.slot, .withdrawn, reply: [])
            desk.submitted(Self.slot)
            desk.saved(Self.slot, .saved)
        }
        #expect(unsent.written.isEmpty && unsent.signatures == 0 && unsent.codes == [.noOffer], "never submitted")
    }

    /// The table's own statuses, for a slot in each state, when Replies are
    /// switched off, a remote stop comes or the app quits: each is written,
    /// though nothing of the table is left by then.
    @Test func aStatusAnOffAskedForIsWrittenAfterTheHostStopped() throws {
        for cause in ReplyKillCause.allCases {
            for state in Table.State.allCases {
                var (table, id) = try Table.holding(state)
                let world = try World()
                world.open(id)
                let step = table.apply(.kill(cause), now: Fixtures.at(2))
                #expect(table.slots.isEmpty, "vacuity: the slot has ended")
                for effect in step.effects {
                    guard case .status(let slot, let code, let reply) = effect else { continue }
                    world.end(slot, code, reply: reply)
                }
                #expect(world.written.count == (cause.asksForStatus ? 1 : 0), "\(cause), \(state)")
                guard let record = world.written.first else { continue }
                #expect(Self.code(record) == (state == .committed ? "unconfirmed" : "withdrawn"), "\(cause), \(state)")
                #expect((Self.reply(record) == nil) == (state == .open), "\(cause), \(state): a digest only once a reply was taken")
            }
        }
    }

    // MARK: An end that asks for no status

    /// A pairing replaced, and an Unpair, asked between the door's answer
    /// and the save's return, with the slot's status handed over in
    /// between: nothing is signed, written or handed on.
    @Test func anEndWithNoStatusBeforeTheSavesReturnSignsNothing() throws {
        for (name, unpairs) in [("a pairing replaced", false), ("an Unpair", true)] {
            for isFirst in [false, true] {
                let world = try World()
                world.open(saved: nil)
                if isFirst { world.raise() }
                world.end()
                if !isFirst { world.raise() }
                if unpairs { #expect(world.pairing.keys.unpair()) }
                world.on { $0.saved(Self.slot, .saved) }
                world.time.advance(.seconds(1_000))
                #expect(world.written.isEmpty && world.pairing.enclave.restoreCount == 0, "\(name)")
                #expect(world.refusals.isEmpty && world.codes == [.overtaken], "\(name)")
            }
        }
    }

    /// The reference is the count read before the slot was minted: one that
    /// moved before the desk was told of the slot counts too.
    @Test func theReferenceIsTheCountHandedIn() throws {
        let world = try World()
        world.on { $0.opened(Self.slot, expires: Self.expires, noStatusCount: 6) }
        world.on { desk in
            desk.submitted(Self.slot)
            desk.saved(Self.slot, .saved)
        }
        world.end()
        #expect(world.written.isEmpty && world.signatures == 0 && world.codes == [.overtaken])
    }

    /// An end that asks for no status while the signature is under way: the
    /// signed status is dropped, and a refusal then goes nowhere.
    @Test func anEndWithNoStatusDuringTheSignatureLeavesNothing() throws {
        for refuses in [false, true] {
            let world = try World(onSign: { raise in raise() })
            world.pairing.enclave.setSignFails(refuses)
            world.open()
            world.end()
            world.time.advance(.seconds(1_000))
            #expect(world.signatures == 1, "vacuity: the signature was under way")
            #expect(world.written.isEmpty && world.codes == [.overtaken], "refused: \(refuses)")
            #expect(world.refusals.isEmpty, "nothing is handed on, refused: \(refuses)")
        }
    }

    /// An Unpair asked after an off, with a signed status waiting for its
    /// next submit: it is not submitted again.
    @Test func anEndWithNoStatusStopsTheNextSubmit() throws {
        let world = try World()
        world.open()
        world.end()
        world.fail(0)
        world.time.advance(.seconds(9))
        world.raise()
        world.time.advance(.seconds(10_000))
        #expect(world.written.count == 1 && world.codes == [.overtaken])
    }

    // MARK: Submitted again

    /// A status not saved is submitted again 10, 30 and 90 s after each
    /// answer, the same signed record each time and signed once, though the
    /// first answer said a definite no; then no more.
    @Test func theSameSignedStatusIsSubmittedAgain() throws {
        let world = try World()
        world.open()
        world.end(reply: Self.digest)
        world.answer(0, [.saveFailed(0, ModifyOperationScript.ck(.permissionFailure)), .batchFailed(ModifyOperationScript.ck(.partialFailure))])
        var made = 1
        for wait in [10, 30, 90] {
            world.time.advance(.seconds(wait - 1))
            #expect(world.written.count == made, "not before \(wait) s")
            world.time.advance(.seconds(1))
            made += 1
            #expect(world.written.count == made, "after \(wait) s")
            world.fail(made - 1)
        }
        world.time.advance(.seconds(300))
        #expect(world.written.count == 4 && world.codes == [.notSaved] && world.time.waiting == 0)
        let signatures: Set<Data?> = Set(world.written.map(Self.signature))
        #expect(signatures.count == 1 && signatures.first??.count == 64, "one signature, on every submit")
        #expect(world.signatures == 1 && Set(world.written.map { $0["time"] as? Date }).count == 1)
    }

    /// Saved on a later submit, or its name found taken: no further submit,
    /// one line, and nothing deleted, on the first submit as on a later one.
    @Test func aNameTakenReadsAsSaved() throws {
        for tries in 0...3 {
            for isTaken in [true, false] {
                let world = try World()
                world.open()
                world.end()
                for (index, wait) in [10, 30, 90].prefix(tries).enumerated() {
                    world.fail(index)
                    world.time.advance(.seconds(wait))
                }
                if isTaken { world.answerTaken(tries) } else { world.confirm(tries) }
                world.time.advance(.seconds(10_000))
                #expect(world.written.count == tries + 1 && world.codes == [isTaken ? .taken : .saved], "taken: \(isTaken), after \(tries)")
                #expect(world.database.submitted.allSatisfy { ($0.recordIDsToDelete ?? []).isEmpty } && world.signatures == 1)
            }
        }
    }

    /// No status is submitted once its names' last deletion is due, 600 s
    /// after the slot's `expires`: not again, and not for the first time.
    @Test func noStatusIsSubmittedPastItsTime() throws {
        #expect(ReplyStatusDesk.graceSeconds == ReplyRecordNames.graceSeconds && ReplyStatusDesk.retryWaits == ReplyRecordNames.retryWaits)
        let again = try World()
        again.open()
        again.time.advance(.seconds(600))
        again.end(Self.slot, .expired)
        again.fail(0)
        again.time.sleep(.seconds(589))
        again.time.advance(.seconds(1))
        #expect(again.written.count == 2, "589 s and 1 s later: 1,190 s in")
        again.fail(1)
        again.time.advance(.seconds(30))
        #expect(again.written.count == 2 && again.codes == [.late])
        let first = try World()
        first.open(saved: nil)
        first.end()
        first.time.sleep(.seconds(1_200))
        first.on { $0.saved(Self.slot, .saved) }
        #expect(first.written.isEmpty && first.codes == [.late])
    }

    // MARK: Refused

    /// Each of the signer's refusals: the status is dropped, though the
    /// signer would sign a moment later, and the refusal's value goes to the
    /// one sink, once, on the desk's queue.
    @Test func aRefusedStatusIsDroppedAndItsRefusalHandedOnOnce() throws {
        let rows: [(MacSignerRefusal, (MacSignerTests.World) -> Void, (MacSignerTests.World) -> Void)] = [
            (.unreadable, { $0.items.setReadAnswer(.failed(status: -25308)) }, { $0.items.setReadAnswer(nil) }),
            (.notLive, { $0.markerMedium.replaceValue(nil) }, { _ in }),
            (.unpairOutstanding, { $0.items.setFailDeletes(true); _ = $0.keys.unpair() }, { _ in }),
            (.restoreRefused, { $0.enclave.setRestoreFails(true) }, { $0.enclave.setRestoreFails(false) }),
            (.keyMismatch, { $0.enclave.setRestoresAs(.init()) }, { $0.enclave.setRestoresAs(nil) }),
            (.signatureRefused, { $0.enclave.setSignFails(true) }, { $0.enclave.setSignFails(false) }),
        ]
        for (refusal, breaks, mends) in rows {
            let world = try World()
            world.open()
            breaks(world.pairing)
            world.end()
            #expect(world.refusals == [refusal], "\(refusal): \(world.refusals)")
            #expect(world.refusalsCameOnTheQueue, "\(refusal)")
            mends(world.pairing)
            world.end()
            world.time.advance(.seconds(10_000))
            let handedOn: [MacSignerRefusal] = [refusal]
            #expect(world.written.isEmpty && world.codes == [.refused], "\(refusal)")
            #expect(world.refusals == handedOn, "\(refusal)")
        }
        let unpaired = try World(paired: false)
        unpaired.open()
        unpaired.end()
        #expect(unpaired.refusals == [.noPairing] && unpaired.written.isEmpty)
        // A digest its code does not allow: the message is refused.
        let unfit = try World()
        unfit.open()
        unfit.end(Self.slot, .delivered, reply: [])
        #expect(unfit.refusals == [.messageRefused] && unfit.written.isEmpty && unfit.signatures == 0)
        #expect(Set(rows.map(\.0) + [.noPairing, .messageRefused]) == Set(MacSignerRefusal.allCases), "every refusal has a row")
    }

    // MARK: What the desk keeps

    /// Neither the desk nor what it holds shows a digest or a signature.
    @Test func theDeskShowsNothingItHolds() throws {
        let world = try World()
        world.open(saved: nil)
        world.end(reply: Self.digest)
        var dumped = ""
        world.on { desk in dump(desk, to: &dumped) }
        world.on { $0.saved(Self.slot, .saved) }
        world.on { desk in dump(desk, to: &dumped) }
        #expect(dumped.contains("ReplyStatusTerms") && dumped.contains("SignedReplyStatus"), "vacuity: both were held")
        // Bytes print as a count of elements, then each: none of the digest's
        // 32 or of the signature's 64.
        var control = ""
        dump(Self.digest, to: &control)
        #expect(control.contains("32 elements"), "vacuity: how bytes print")
        for shape in ["32 elements", "64 elements", "32 bytes", "64 bytes"] {
            #expect(!dumped.contains(shape), "'\(shape)' in what the desk shows")
        }
        #expect(ReplyStatusLine.allCases.map(\.code) == ReplyStatusLine.allCases.map { "reply.status." + $0.rawValue })
    }
}
