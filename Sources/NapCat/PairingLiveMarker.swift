import Foundation
import NapCatWire

// #339 (Refs #268, #161): the pairing's live marker: the stored iPhone key
// counts as a pairing only while this marker names it. Design:
// design/remote-approvals.md, "Slice S-PAIR".
//
// One small file in the approvals folder, beside the outstanding-Unpair
// record: two lines, `napcat-pairing-live-v2` (#355: pairing v2) and `item:`
// followed by the SHA-256 of the stored item's text.
//
// FAIL-CLOSED: the slot reads the marker at every read, before the item; no
// marker, a marker that cannot be read or reads in any other form, and a
// marker that names another item each count as no pairing. The form has no
// value that names every item.
//
// Written by Codes Match alone, after the key is stored and read back.
// Removed first by Unpair and by Try Again, before the Unpair is recorded
// and before the keychain is asked for anything; this run counts it as
// removed from before the removal is asked for, whatever the Mac answers,
// until a new key's marker is written. A removal the Mac refused stays owed
// for the run and is tried again. No launch writes one.
//
// #355: a marker of the earlier form (its first line
// `napcat-pairing-live-v1`) names nothing: it reads as no marker. Its first
// line alone is read for display (`holdsEarlierForm`), so the pane can say
// to pair again; that reading never names an item.
// UNPRIVILEGED — no sudo, no subprocess.

/// The pairing's live marker over one text item (`medium`: the app's file,
/// `UnpairRecordFile`; tests a fake) and, for this run, whether it was
/// removed. Every member may be called from any thread.
final class PairingLiveMarker: @unchecked Sendable {
    /// The app's marker: its file in the approvals folder. Referenced by
    /// the app wiring only.
    static let markerFile = PairingLiveMarker(medium: UnpairRecordFile.pairingLive)

    /// The marker's first line.
    static let header = "napcat-pairing-live-v2"
    /// #355: the first line of the earlier form, for display alone.
    static let earlierHeader = "napcat-pairing-live-v1"

    private let medium: any TopicStore
    /// Guards the memory below alone; no I/O runs under it.
    private let lock = NSLock()
    /// One mutation at a time: `mark`, `remove` and `removeOwed` never
    /// interleave. A reading waits on none of them.
    private let mutation = NSLock()
    /// Removed this run: set before a removal is asked for, cleared only by
    /// a marker write that counted. While set, the marker names nothing.
    private var removed = false
    /// A removal asked for and not yet counted.
    private var owed = false

    init(medium: any TopicStore) {
        self.medium = medium
    }

    /// The item the marker names now: nil while it was removed this run
    /// (no file is read then), and nil for no marker, a read the Mac
    /// refused, or a text in any other form. A removal asked for while the
    /// file is read wins.
    func reading() -> [UInt8]? {
        guard !locked({ removed }) else { return nil }
        guard case .found(let text) = medium.read(), !locked({ removed }) else { return nil }
        return Self.item(from: text)
    }

    /// Whether a marker reading names the item a read of the slot found:
    /// only when a marker and an item are both there and the two are equal.
    static func names(_ marker: [UInt8]?, _ held: TopicStoreRead) -> Bool {
        guard let marker, let item = UnpairRecord.digest(of: held) else { return false }
        return marker == item
    }

    /// Codes Match, once the key is stored and read back as `held`: the
    /// marker names that item. True only when the Mac took the write and the
    /// marker's text reads back; then it ends "removed this run" and any
    /// removal owed.
    func mark(naming held: TopicStoreRead) -> Bool {
        guard let item = UnpairRecord.digest(of: held) else { return false }
        let text = Self.text(naming: item)
        return mutate {
            guard medium.write(text), medium.read() == .found(text) else { return false }
            locked {
                removed = false
                owed = false
            }
            return true
        }
    }

    /// Unpair, Try Again, or a marker write that did not count: removed
    /// this run from now, whatever the Mac answers, then the file is
    /// removed. Owed until a removal counts.
    func remove() {
        mutate {
            locked {
                removed = true
                owed = true
            }
            removeStored()
        }
    }

    /// The removal this run still owes, tried again; nothing is called when
    /// none is owed.
    func removeOwed() {
        mutate {
            guard locked({ owed }) else { return }
            removeStored()
        }
    }

    /// Whether a removal is owed (no I/O).
    var removalOwed: Bool { locked { owed } }

    /// #355: whether the file holds a marker of the earlier form — its first
    /// line the earlier header. Display only (the pane's "pair again"): it
    /// names no item.
    func holdsEarlierForm() -> Bool {
        guard case .found(let text) = medium.read() else { return false }
        return text.hasPrefix(Self.earlierHeader + "\n")
    }

    /// A removal counts only when the Mac took it and a read then finds no
    /// marker.
    private func removeStored() {
        guard medium.delete(), medium.read() == .notFound else { return }
        locked { owed = false }
    }

    private func mutate<T>(_ body: () -> T) -> T {
        mutation.lock()
        defer { mutation.unlock() }
        return body()
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // MARK: - The stored text (pure, read strictly)

    /// Two lines, each ending in a line feed:
    ///
    ///     napcat-pairing-live-v1
    ///     item:<64 lowercase hex digits>
    static func text(naming item: [UInt8]) -> String {
        header + "\n" + "item:" + ApprovalSigning.lowercaseHex(item) + "\n"
    }

    /// The item `text` names, or nil for anything but exactly that form.
    static func item(from text: String) -> [UInt8]? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 3, lines[0] == header, lines[2].isEmpty, lines[1].hasPrefix("item:") else { return nil }
        guard let item = PairedKeyStore.bytes(fromLowercaseHex: String(lines[1].dropFirst("item:".count))),
              item.count == ApprovalSigning.digestByteCount else { return nil }
        return item
    }
}
