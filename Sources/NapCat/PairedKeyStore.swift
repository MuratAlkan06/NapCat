import CryptoKit
import Foundation
import NapCatWire

// F4 slice S-PAIR-C1 (#168, Refs #161): the Mac's ONE paired-phone slot.
// Design: design/remote-approvals.md, "Slice S-PAIR".
//
// What the Mac keeps of a pairing is the phone's PUBLIC key, its code and
// when it was paired: one keychain item (`KeychainItemName.pairedPhone`),
// through the same store the ntfy topic uses — the login keychain, this Mac
// only, never synchronized (the item asks for no synchronization, and the
// file-based login keychain does not sync through iCloud at all), so no
// other device on the account can write a key into it. The frozen design
// named the data-protection keychain "consistent with the topic store"; the
// topic store is the login keychain because an ad-hoc `make` build carries
// no keychain entitlement, and the never-synchronized property the design
// needed holds there (KeychainTopicStoreTests lint-locks both).
//
// ONE SLOT, swapped whole: a pairing replaces the item in place (one keychain
// update, or one add when there is none), so the Mac holds the old key or the
// new one, never a mix and never two. Unpair asks the keychain to delete
// it. `commit` is reached from the ceremony's Codes Match alone
// (PairingStructureTests).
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

/// The paired phone as the Mac keeps it: its public key, its code (the
/// first 48 bits of SHA-256 over that key, computed here) and when it was
/// paired, in whole seconds.
struct PairedPhone: Equatable, Sendable {
    /// x9.63, 65 bytes.
    let publicKey: [UInt8]
    let fingerprint: PairingFingerprint
    let pairedAt: Date

    /// nil unless `publicKey` is a P-256 public key in its x9.63 form.
    init?(publicKey: [UInt8], pairedAt: Date) {
        guard publicKey.count == ApprovalSigning.publicKeyByteCount, publicKey.first == 0x04,
              (try? P256.Signing.PublicKey(x963Representation: publicKey)) != nil,
              let fingerprint = PairingFingerprint(digest: Array(SHA256.hash(data: publicKey))),
              pairedAt.timeIntervalSince1970.isFinite, pairedAt.timeIntervalSince1970 >= 0 else { return nil }
        self.publicKey = publicKey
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
/// hands it `KeychainTopicStore.pairedPhoneKeychain`; tests a fake), the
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
    static let header = "napcat-paired-v1"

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

    /// THE one write: `phone` becomes the paired phone, replacing any
    /// earlier pairing in one step. False when the keychain refused the
    /// write; then the slot is as it was. #247: a key written replaces
    /// whatever an outstanding Unpair named, so the record goes after it.
    /// #339: the key is read back and must be the text written; then the
    /// live marker is written, naming the item as read back. True only once
    /// that marker write counted. A marker write that did not count is
    /// followed by the marker's removal: the new key is stored and counts as
    /// no pairing.
    func commit(_ phone: PairedPhone) -> Bool {
        guard items.write(Self.text(of: phone)) else { return false }
        let stored = items.read()
        guard stored == .found(Self.text(of: phone)) else { return false }
        guard liveMarker.mark(naming: stored) else {
            liveMarker.remove()
            return false
        }
        unpairs.clear()
        return true
    }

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

    /// Four lines, each ending in a line feed:
    ///
    ///     napcat-paired-v1
    ///     key:<130 lowercase hex digits>
    ///     fingerprint:<12 lowercase hex digits>
    ///     paired:<unix seconds, base 10, no leading zeros>
    static func text(of phone: PairedPhone) -> String {
        [header, "key:" + ApprovalSigning.lowercaseHex(phone.publicKey), "fingerprint:" + phone.fingerprint.lowercaseHex,
         "paired:" + String(Int(phone.pairedAt.timeIntervalSince1970))].map { $0 + "\n" }.joined()
    }

    /// The phone `text` holds, or nil for anything but exactly that form —
    /// and for a stored code that is not the key's own.
    static func phone(from text: String) -> PairedPhone? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 5, lines[0] == header, lines[4].isEmpty,
              let keyHex = value(lines[1], "key:"), let key = bytes(fromLowercaseHex: keyHex),
              let codeHex = value(lines[2], "fingerprint:"), let code = PairingFingerprint(lowercaseHex: codeHex),
              let secondsText = value(lines[3], "paired:"), let seconds = Int(secondsText), seconds >= 0,
              String(seconds) == secondsText,
              let phone = PairedPhone(publicKey: key, pairedAt: Date(timeIntervalSince1970: TimeInterval(seconds))),
              phone.fingerprint == code else { return nil }
        return phone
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
