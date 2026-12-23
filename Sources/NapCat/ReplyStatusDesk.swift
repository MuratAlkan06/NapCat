import Foundation
import NapCatWire

// F4 replies: the desk that writes one signed status for each reply slot
// (#388). Built on one line, in the Replies wiring (lint-locked). Design:
// design/remote-approvals.md, "Replies: the Mac's records".
//
// - A slot's status is the table's word for what became of its offer: the
//   code and the reply's digest exactly as the table handed them, with one
//   clock read. It is signed once, by the Mac's signer, and that one signed
//   record is what every submit carries.
// - It is written only for an offer that was submitted and whose save came
//   back saved or not confirmed, and only while no end that asks for no
//   status has come since the slot was opened.
// - The desk decides nothing about the pairing and reads nothing of a
//   refusal: a status whose signature is refused is dropped, and the
//   refusal's value goes to the one sink handed in.
// - The queue, the signer, the writer, the clock, the count's read, the
//   refusal sink and the audit are handed in. Every call is made on that
//   queue and every step runs there; it holds no lock and waits on nothing
//   but the signature itself.

/// What came of a slot's status, one closed code each.
enum ReplyStatusLine: String, CaseIterable, Sendable {
    /// iCloud confirmed the signed record.
    case saved
    /// A record is there already under the status's name: read as saved.
    case taken
    /// The offer was never submitted, or its save came back failed or taken.
    case noOffer
    /// An end that asks for no status came since the slot was opened.
    case overtaken
    /// The signer refused.
    case refused
    /// Its names' last deletion was due before it was saved.
    case late
    /// Not saved by its last submit.
    case notSaved

    var code: String { "reply.status." + rawValue }
}

/// One status for each slot, signed once.
///
/// The slot's own record is opened with the no-status count its owner read
/// before the slot was minted; that value is never read again as the
/// reference. The count is read before the signature, after it, before a
/// refusal is looked at, and before each re-submit: once it has moved,
/// nothing is signed, submitted or handed on for the slot.
final class ReplyStatusDesk: @unchecked Sendable {
    /// How long after a slot's `expires` its status may still be submitted:
    /// until its names' last deletion is due.
    static let graceSeconds = 600
    /// The waits before the signed status is submitted again.
    static let retryWaits: [Duration] = [.seconds(10), .seconds(30), .seconds(90)]

    /// Where the slot's offer stands.
    private enum OfferSave {
        case notSubmitted, out
        /// Saved, or not confirmed: a phone may show it.
        case standing
        /// Failed, or its name taken.
        case gone
    }

    private struct SlotStatus {
        let noStatusCount: Int
        let until: ContinuousClock.Instant
        var offer = OfferSave.notSubmitted
        /// Whether the table's one status for the slot has come.
        var isAsked = false
        /// The status until it is signed.
        var held: ReplyStatusTerms?
        /// The one signed status, until it is saved or dropped.
        var signed: SignedReplyStatus?
        var tries = 0
    }

    private let signer: MacSigner
    private let writer: ReplyRecordWriter
    private let queue: DispatchQueue
    private let clock: @Sendable () -> ReplyClockReading
    private let after: ReplyFlowTimer.After
    private let noStatusCount: @Sendable () -> Int
    private let refused: @Sendable (MacSignerRefusal) -> Void
    private let audit: @Sendable (ReplySlotID, ReplyStatusLine) -> Void
    private var slots: [ReplySlotID: SlotStatus] = [:]

    /// `noStatusCount`: the count of ends that ask for no status, read from
    /// any queue. `refused`: the one refusal sink. `after`: one pass later,
    /// on `queue` (tests hand in their own).
    init(signer: MacSigner, writer: ReplyRecordWriter, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,
         after: ReplyFlowTimer.After? = nil, noStatusCount: @escaping @Sendable () -> Int,
         refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplySlotID, ReplyStatusLine) -> Void) {
        self.signer = signer
        self.writer = writer
        self.queue = queue
        self.clock = clock
        self.after = after ?? ReplyFlowTimer.on(queue)
        self.noStatusCount = noStatusCount
        self.refused = refused
        self.audit = audit
    }

    /// A slot was minted: `noStatusCount` is the count read before its mint.
    /// Slots past their time are let go here.
    func opened(_ slot: ReplySlotID, expires: Int, noStatusCount count: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        let reading = clock()
        slots = slots.filter { reading.continuous < $0.value.until }
        guard slots[slot] == nil else { return }
        slots[slot] = SlotStatus(noStatusCount: count, until: reading.continuous + .seconds(max(0, expires - reading.wall) + Self.graceSeconds))
    }

    /// The slot's offer was handed to the save.
    func submitted(_ slot: ReplySlotID) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard slots[slot]?.offer == .notSubmitted else { return }
        slots[slot]?.offer = .out
    }

    /// The offer's save came back: a status held for it is written or
    /// dropped now.
    func saved(_ slot: ReplySlotID, _ save: ReplyRecordSave) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard slots[slot]?.offer == .out else { return }
        slots[slot]?.offer = switch save {
        case .saved, .unconfirmed: .standing
        case .failed, .taken: .gone
        }
        settle(slot)
    }

    /// The table's status for the slot, the first alone: held while the
    /// offer's save is out. A slot never opened has none.
    func status(_ slot: ReplySlotID, _ code: ReplyStatusCode, reply: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard slots[slot]?.isAsked == false else { return }
        slots[slot]?.isAsked = true
        slots[slot]?.held = ReplyStatusTerms(slot: slot, code: Self.wireCode(code), time: clock().wall, reply: reply)
        settle(slot)
    }

    private func settle(_ slot: ReplySlotID) {
        guard let status = slots[slot], let terms = status.held else { return }
        switch status.offer {
        case .out: return
        case .standing: sign(slot, terms)
        case .notSubmitted, .gone: end(slot, .noOffer)
        }
    }

    /// THE signature of a slot's status, once. The count is read before it
    /// and again after it, before the answer is looked at.
    private func sign(_ slot: ReplySlotID, _ terms: ReplyStatusTerms) {
        guard isCurrent(slot) else { return end(slot, .overtaken) }
        let answer = signer.signStatus(terms)
        guard isCurrent(slot) else { return end(slot, .overtaken) }
        slots[slot]?.held = nil
        switch answer {
        case .signed(let status):
            slots[slot]?.signed = status
            submit(slot)
        case .refused(let refusal):
            end(slot, .refused)
            refused(refusal)
        }
    }

    /// Submits the one signed status, while its names' last deletion is not
    /// yet due.
    private func submit(_ slot: ReplySlotID) {
        guard let entry = slots[slot], let status = entry.signed else { return }
        guard clock().continuous < entry.until else { return end(slot, .late) }
        writer.save(status) { [queue, weak self] save in
            queue.async { self?.answered(slot, save) }
        }
    }

    private func answered(_ slot: ReplySlotID, _ save: ReplyRecordSave) {
        guard let entry = slots[slot], entry.signed != nil else { return }
        switch save {
        case .saved: end(slot, .saved)
        case .taken: end(slot, .taken)
        case .unconfirmed, .failed:
            guard entry.tries < Self.retryWaits.count else { return end(slot, .notSaved) }
            slots[slot]?.tries += 1
            after(Self.retryWaits[entry.tries]) { [weak self] in self?.again(slot) }
        }
    }

    private func again(_ slot: ReplySlotID) {
        guard slots[slot]?.signed != nil else { return }
        guard isCurrent(slot) else { return end(slot, .overtaken) }
        submit(slot)
    }

    /// Whether no end that asks for no status came since before the slot was
    /// minted.
    private func isCurrent(_ slot: ReplySlotID) -> Bool {
        slots[slot]?.noStatusCount == noStatusCount()
    }

    /// The slot's status is done: its terms and its signed record are let
    /// go, with one line. The slot takes no other status.
    private func end(_ slot: ReplySlotID, _ line: ReplyStatusLine) {
        slots[slot]?.held = nil
        slots[slot]?.signed = nil
        audit(slot, line)
    }

    /// The wire's code for the table's: seven each.
    static func wireCode(_ code: ReplyStatusCode) -> ReplyWire.StatusCode {
        switch code {
        case .delivered: .delivered
        case .unconfirmed: .unconfirmed
        case .notDelivered: .notDelivered
        case .answeredAtMac: .answeredAtMac
        case .expired: .expired
        case .refused: .refused
        case .withdrawn: .withdrawn
        }
    }
}
