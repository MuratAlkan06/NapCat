import CryptoKit
import Foundation
import NapCatWire

// F4 slice S-PAIR-C1 (#168, Refs #161): the Mac's ONE paired-phone slot.
// Design: design/remote-approvals.md, "Slice S-PAIR" and (#355) "Pairing v2".
//
// #355, PAIRING V2: what the Mac keeps of a pairing is ONE keychain item
// (`KeychainItemName.pairingV2`) in the data-protection keychain, this Mac
// only, never synchronized: the phone's PUBLIC key, the Mac's own pairing key
// (its public half, and the Secure Enclave's block of it, which only this
// Mac's enclave can use), the code taken over both public keys, and when they
// were paired. The two keys are stored and swapped together. The earlier
// pairing's login-keychain item is never read: a pairing made before pairing
// v2 reads as no pairing, and the owner pairs again.
//
// ONE SLOT, swapped whole: a pairing replaces the item in place (one keychain
// update, or one add when there is none), so the Mac holds the old pairing or
// the new one, never a mix and never two. Unpair asks the keychain to delete
// it. `commit` is reached from the ceremony's Codes Match alone
// (PairingStructureTests).
//
// THE BLOCK is no member of `PairedPhone` or `PairedPhoneRead`: the slot's
// readings carry public data only. The signer alone gets the block, through
// one signer-only read (`macKeyRead()`) that reads the slot as `read()` does,
// in one item read; and the item text that holds it is built and parsed here
// alone, privately.
//
// AN UNPAIR THAT HAS NOT GONE THROUGH (#247): Unpair records the item it is
// asked to remove (`UnpairRecord`) before the keychain is asked to delete it,
// and every read of the slot — the decision verifier's included — reads that
// record: while it holds what the slot holds, the slot reads
// `.unpairOutstanding`, no pairing, during this run and after a relaunch.
// The record goes once the deletion went through or a new key was written.
// Try Again deletes only while the record holds what the slot reads, and
// drops a record that holds nothing stored. #268: the record is kept twice,
// and either copy alone holds the key. #339: the item counts as a pairing
// only while the live marker names it (`PairingLiveMarker`); the slot reads
// the marker before the item at every read.
//
// NOTHING ARMS here. Since S-PAIR-C2 (#181) the decision verifier reads this
// slot at each verification, its one reader on the decision path (`read()`
// pinned whole, DecisionSinkStructureTests); since #316 the toggle's arming
// check reads it too, as each prompt opens, and arms only on `.paired`.
// UNPRIVILEGED — no sudo, no PLAN §4 command, no subprocess.

/// The paired phone as the Mac keeps it: its public key, the Mac's own
/// pairing key's public half, their code (#355: the first 48 bits of the
/// pairing digest over both keys, computed here) and when they were paired,
/// in whole seconds.
struct PairedPhone: Equatable, Sendable {
    /// The phone's key, x9.63, 65 bytes.
    let publicKey: [UInt8]
    /// #355: the Mac's own pairing key's public half, x9.63, 65 bytes.
    let macKey: [UInt8]
    let fingerprint: PairingFingerprint
    let pairedAt: Date

    /// nil unless both keys are P-256 public keys in their x9.63 form, and
    /// two different keys.
    init?(publicKey: [UInt8], macKey: [UInt8], pairedAt: Date) {
        guard publicKey.count == ApprovalSigning.publicKeyByteCount, publicKey.first == 0x04,
              (try? P256.Signing.PublicKey(x963Representation: publicKey)) != nil,
              (try? P256.Signing.PublicKey(x963Representation: macKey)) != nil,
              let input = PairingV2.pairingDigestInput(phoneKey: publicKey, macKey: macKey),
              let fingerprint = PairingFingerprint(digest: Array(SHA256.hash(data: input))),
              pairedAt.timeIntervalSince1970.isFinite, pairedAt.timeIntervalSince1970 >= 0 else { return nil }
        self.publicKey = publicKey
        self.macKey = macKey
        self.fingerprint = fingerprint
        self.pairedAt = Date(timeIntervalSince1970: pairedAt.timeIntervalSince1970.rounded(.down))
    }
}

/// What one read of the slot found.
enum PairedPhoneRead: Equatable, Sendable {
    case paired(PairedPhone)
    case notPaired
    /// The keychain refused, or the item is not a pairing this build reads.
    /// Counts as no pairing (fail-dark); a new pairing replaces it.
    case unreadable
    /// #247: the owner asked Unpair to remove the stored item and the
    /// removal has not gone through (`UnpairRecord`). Counts as no pairing,
    /// whatever the item holds; a deletion or a new pairing ends it.
    case unpairOutstanding
    /// #339: an item is stored and reads as a pairing, and no live marker
    /// names it. Counts as no pairing; a new pairing or Unpair… ends it.
    case notLive
}

/// The paired-phone slot over a keychain text item (`TopicStore`: the app
/// hands it `KeychainTopicStore.pairingV2Keychain`; tests a fake), the
/// outstanding-Unpair record (#247: the app hands it
/// `UnpairRecord.approvalsFolder`; tests a record over a fake) and the
/// pairing's live marker (#339: the app hands it
/// `PairingLiveMarker.markerFile`; tests a marker over a fake).
struct PairedKeyStore: Sendable {
    /// Private (the C1 security review's R3): nothing but the slot's own
    /// `read`, `commit`, `unpair` and `retryUnpair` reaches the item — no
    /// alias of it and no key path to it (PairingStructureTests).
    private let items: any TopicStore
    /// #247: what an Unpair asked to remove, until the removal went through.
    private let unpairs: UnpairRecord
    /// #339: the marker that names the item while its pairing is live.
    private let liveMarker: PairingLiveMarker

    init(items: any TopicStore, unpairs: UnpairRecord, liveMarker: PairingLiveMarker) {
        self.items = items
        self.unpairs = unpairs
        self.liveMarker = liveMarker
    }

    /// The stored text's first line.
    static let header = "napcat-paired-v2"

    /// The slot as it reads now. #247: an item an outstanding Unpair holds
    /// reads as `.unpairOutstanding`, whatever it holds. The record is read
    /// first, and that one reading decides, so an item can never be judged
    /// by a record state taken after a later key write removed the record.
    /// #339: then the live marker, before the item: an item that reads as
    /// a pairing is `.paired` only while that marker reading names it, and
    /// `.notLive` otherwise.
    func read() -> PairedPhoneRead {
        let outstanding = unpairs.reading()
        let marker = liveMarker.reading()
        let held = items.read()
        if outstanding.holds(held) { return .unpairOutstanding }
        switch held {
        case .found(let text):
            guard let phone = Self.phone(from: text) else { return .unreadable }
            return PairingLiveMarker.names(marker, held) ? .paired(phone) : .notLive
        case .notFound: return .notPaired
        case .failed: return .unreadable
        }
    }

    /// #355: the signer's read, and its alone (`MacSigner`): the slot read
    /// as `read()` reads it — the record, then the marker, then the item,
    /// once — and, on `.paired` alone, the Mac key block that same item
    /// read holds, with (#371) the paired phone that same item holds: its
    /// two public keys. Any other reading hands out no block.
    func macKeyRead() -> MacKeyRead {
        let outstanding = unpairs.reading()
        let marker = liveMarker.reading()
        let held = items.read()
        if outstanding.holds(held) { return .unsigned(.unpairOutstanding) }
        switch held {
        case .found(let text):
            guard let pairing = Self.pairing(from: text) else { return .unsigned(.unreadable) }
            return PairingLiveMarker.names(marker, held) ? .paired(pairing.block, pairing.phone) : .unsigned(.notLive)
        case .notFound: return .unsigned(.notPaired)
        case .failed: return .unsigned(.unreadable)
        }
    }

    /// THE one write: `phone` becomes the paired phone, with `block` the
    /// Mac's key for it, replacing any earlier pairing in one step. False
    /// when the block was not made with the phone's Mac key or is outside
    /// its bound, or the keychain refused the write; then the slot is as it
    /// was. #247: a key written replaces whatever an outstanding Unpair
    /// named, so the record goes after it. #339: the item is read back and
    /// must be the text written; then the live marker is written, naming
    /// the item as read back. True only once that marker write counted. A
    /// marker write that did not count is followed by the marker's removal:
    /// the new item is stored and counts as no pairing. #355: between the
    /// read-back and the marker, `selfTest` must pass over the block as the
    /// item read back holds it (the signer's own path); otherwise no marker
    /// is written and the item counts as no pairing.
    func commit(_ phone: PairedPhone, block: MacKeyBlock, selfTest: (MacKeyBlock) -> Bool) -> Bool {
        guard let text = Self.text(of: phone, block: block), items.write(text) else { return false }
        let stored = items.read()
        guard case .found(let readBack) = stored, readBack == text, let kept = Self.pairing(from: readBack)?.block, selfTest(kept) else {
            return false
        }
        guard liveMarker.mark(naming: stored) else {
            liveMarker.remove()
            return false
        }
        unpairs.clear()
        return true
    }

    /// #355: whether the live marker's file holds a marker of the earlier
    /// pairing's form (`PairingLiveMarker.holdsEarlierForm`). Display only
    /// — the pane's "pair again" — and no keychain read is made for it.
    var holdsEarlierPairing: Bool { liveMarker.holdsEarlierForm() }

    /// Unpair, once the owner confirmed it: #339: the live marker is
    /// removed first; then the item the slot holds now is recorded as the
    /// one to remove (#247), BEFORE the keychain is asked to delete it. True
    /// when the slot is empty — deleted now, or never there.
    func unpair() -> Bool {
        liveMarker.remove()
        unpairs.record(items.read())
        return removeRecorded()
    }

    /// #247: Try Again — the outstanding Unpair's own deletion. Try Again
    /// deletes only while the record holds what the slot reads; a record
    /// that no longer holds anything stored goes. True when the item Unpair
    /// was asked to remove is gone. #339: while the record holds it, the
    /// live marker is removed before the deletion is asked for.
    func retryUnpair() -> Bool {
        guard unpairs.holds(items.read()) else {
            unpairs.clear()
            return true
        }
        liveMarker.remove()
        return removeRecorded()
    }

    /// The deletion: the record goes only once the keychain deleted the item.
    private func removeRecorded() -> Bool {
        guard items.delete() else { return false }
        unpairs.clear()
        return true
    }

    /// #268: how this run's outstanding-Unpair record stands (no I/O).
    /// #343: not saved yet (`.unrecorded`) only while the Mac has accepted
    /// neither the removal of the live marker nor the write of the record's
    /// file; once either is accepted, `.kept`.
    var unpairStanding: UnpairRecord.Standing {
        let standing = unpairs.standing
        return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing
    }

    /// #268: writes this run's record to each stored copy still owed.
    /// #339: first, the live marker's removal this run still owes.
    func keepUnpairRecord() {
        liveMarker.removeOwed()
        unpairs.writeOwed()
    }

    // MARK: - The stored text (pure, read strictly)

    /// #355: the largest Mac key block the item holds.
    static let maxMacKeyBlockByteCount = 4_096

    /// The longest legal item text: its six lines at their longest (the
    /// two keys, the largest block, the code, the largest whole second). A
    /// longer text is refused before it is split.
    static let maxItemByteCount = [header, phoneLabel + hexOf(ApprovalSigning.publicKeyByteCount),
                                   macLabel + hexOf(ApprovalSigning.publicKeyByteCount), macKeyLabel + hexOf(maxMacKeyBlockByteCount),
                                   codeLabel + hexOf(6), pairedLabel + String(Int.max)].reduce(0) { $0 + $1.utf8.count + 1 }

    static let phoneLabel = "phone:"
    static let macLabel = "mac:"
    static let macKeyLabel = "mackey:"
    static let codeLabel = "fingerprint:"
    static let pairedLabel = "paired:"

    /// Six lines, each ending in a line feed:
    ///
    ///     napcat-paired-v2
    ///     phone:<130 lowercase hex digits>
    ///     mac:<130 lowercase hex digits>
    ///     mackey:<2 to 8,192 lowercase hex digits, an even count>
    ///     fingerprint:<12 lowercase hex digits>
    ///     paired:<unix seconds, base 10, no leading zeros>
    ///
    /// nil when `block` was not made with the phone's Mac key, or is outside
    /// its bound.
    private static func text(of phone: PairedPhone, block: MacKeyBlock) -> String? {
        guard block.macKey == phone.macKey, block.isWithinBound else { return nil }
        return [header, phoneLabel + ApprovalSigning.lowercaseHex(phone.publicKey), macLabel + ApprovalSigning.lowercaseHex(phone.macKey),
                macKeyLabel + ApprovalSigning.lowercaseHex(block.enclaveBlock), codeLabel + phone.fingerprint.lowercaseHex,
                pairedLabel + String(Int(phone.pairedAt.timeIntervalSince1970))].map { $0 + "\n" }.joined()
    }

    /// The phone `text` holds, or nil for anything but exactly that form —
    /// and for a stored code that is not the two keys' own.
    static func phone(from text: String) -> PairedPhone? {
        pairing(from: text)?.phone
    }

    /// The phone and the Mac key block `text` holds, read strictly: no
    /// longer than the longest legal text, checked first; the exact first
    /// line; each line's label; both keys P-256 points and two keys; the
    /// block's digits counted and checked before they are decoded; the code
    /// recomputed from both keys; nothing after the last line feed.
    private static func pairing(from text: String) -> (phone: PairedPhone, block: MacKeyBlock)? {
        guard text.utf8.count <= maxItemByteCount else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 7, lines[0] == header, lines[6].isEmpty,
              let phoneHex = value(lines[1], phoneLabel), let phoneKey = bytes(fromLowercaseHex: phoneHex),
              let macHex = value(lines[2], macLabel), let macKey = bytes(fromLowercaseHex: macHex),
              let blockHex = value(lines[3], macKeyLabel), isMacKeyBlockHex(blockHex), let block = bytes(fromLowercaseHex: blockHex),
              let codeHex = value(lines[4], codeLabel), let code = PairingFingerprint(lowercaseHex: codeHex),
              let secondsText = value(lines[5], pairedLabel), let seconds = Int(secondsText), seconds >= 0,
              String(seconds) == secondsText,
              let phone = PairedPhone(publicKey: phoneKey, macKey: macKey, pairedAt: Date(timeIntervalSince1970: TimeInterval(seconds))),
              phone.fingerprint == code else { return nil }
        return (phone, MacKeyBlock(enclaveBlock: block, macKey: macKey))
    }

    /// The `mackey` digits: an even count of 2 to twice the largest block,
    /// each a lowercase hex digit.
    private static func isMacKeyBlockHex(_ digits: String) -> Bool {
        let count = digits.utf8.count
        return count.isMultiple(of: 2) && (2...hexOf(maxMacKeyBlockByteCount).utf8.count).contains(count)
            && digits.utf8.allSatisfy { nibble($0) != nil }
    }

    /// `count` bytes' worth of hex digits (a length, for the bounds).
    private static func hexOf(_ count: Int) -> String {
        String(repeating: "00", count: count)
    }

    private static func value(_ line: String, _ label: String) -> String? {
        line.hasPrefix(label) ? String(line.dropFirst(label.count)) : nil
    }

    /// The bytes of lowercase hex text in its one form (two digits a byte).
    static func bytes(fromLowercaseHex text: String) -> [UInt8]? {
        let digits = Array(text.utf8)
        guard digits.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = nibble(digits[index]), let low = nibble(digits[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
        }
        return bytes
    }

    private static func nibble(_ digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return digit - UInt8(ascii: "a") + 10
        default: return nil
        }
    }
}

// MARK: - Never printed, dumped or reflected (S-PAIR-C1.5, the C1.5 security review's R1)

/// The slot's item is the slot's alone (PairingStructureTests locks 1 and 7):
/// the slot prints, debug-prints, dumps and reflects as a fixed word and
/// nothing more, so no print, description or `Mirror`-based walk, from any
/// file and through any wrapper, reaches its private item to write it. It
/// does NOT stop runtime reflection (the Swift runtime's field reader and
/// the ObjC runtime's ivar reader both ignore `CustomReflectable`): lock 7's
/// bans stop them — the Swift one by name, the ObjC one by its C API — not
/// this redaction; raw-pointer reads remain the accepted R-1 residual.
extension PairedKeyStore: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "paired key slot (redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
