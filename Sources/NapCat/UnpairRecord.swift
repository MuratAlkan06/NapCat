import CryptoKit
import Darwin
import Foundation
import NapCatSeam
import NapCatWire

// #247 (Refs #240, #161): the record of an OUTSTANDING Unpair — the owner
// asked Unpair to remove the paired iPhone's key, and the removal has not
// gone through. Design: design/remote-approvals.md, "Slice S-PAIR".
//
// The slot (`PairedKeyStore`) reads it at every read, the decision
// verifier's among them: while it stands, the item it names counts as no
// pairing, so no decision signed by that key verifies — during this run and
// after a relaunch.
//
// FAIL-CLOSED. The record names the stored item by the SHA-256 of its text
// (the item holds a public key, so its digest is no secret), or names none
// when the keychain refused the read as Unpair ran. A copy that cannot be
// read, or reads in any other form, names none. A record that names none
// holds whatever the slot holds. It is written BEFORE the keychain is asked
// to delete the key, and removed only once a deletion went through, a new
// key was written over the item, or Try Again found that the record holds
// nothing stored. This run keeps it in memory as well, from before the
// first write, so it holds in the running app whatever the writes answer.
//
// Where it lives (#268: kept twice): one small file in the approvals
// folder, beside the seam's socket (`UnpairRecordFile.fileName`), read as a
// regular file only and never through a symlink, replaced by rename and
// never written through; and the same text under one key of NapCat's own
// preferences (`UnpairRecordPreference`), read from that domain alone and
// never through the defaults search list. Either copy alone holds the key,
// and no copy's absence ends what another holds. A write the Mac refused
// stays owed for the run and is tried again (`writeOwed`); only the run
// that made a record writes it. A missing folder or file, or no value under
// the key, is no copy; any other failure to read one is a copy that names
// none.
// UNPRIVILEGED — no sudo, no subprocess.

/// The outstanding-Unpair record: in two stored copies (`medium`, the file,
/// and `preference`, the preferences copy; each a text item) and, for this
/// run, in memory as well. Every member may be called from any thread.
final class UnpairRecord: @unchecked Sendable {
    /// The app's record: the file in the approvals folder and the copy in
    /// NapCat's own preferences. Referenced by the app wiring only.
    static let approvalsFolder = UnpairRecord(medium: UnpairRecordFile.approvalsFolder, preference: UnpairRecordPreference.ownPreferences)

    /// The record's first line.
    static let header = "napcat-unpair-v1"
    /// The second line's value when the record names no item.
    static let unknownItem = "unknown"

    /// What one record names: the SHA-256 of the stored item's text, or nil
    /// for none (then it holds whatever is stored).
    struct Named: Equatable, Sendable {
        let item: [UInt8]?
    }

    /// How this run's record stands (#268), read with no I/O. #343: by the
    /// write of its file alone.
    enum Standing: Equatable, Sendable {
        /// This run made no record, or its record was cleared.
        case none
        /// This run's record, with its file's write accepted by the Mac.
        case kept
        /// This run's record, while the Mac has not accepted the write of
        /// its file.
        case unrecorded
    }

    private let medium: any TopicStore
    private let preference: any TopicStore
    /// Guards the memory below alone; no I/O runs under it.
    private let lock = NSLock()
    /// One mutation at a time: `record`, `clear` and `writeOwed` never
    /// interleave. A reading waits on none of them.
    private let mutation = NSLock()
    /// This run's record, set before its first write: gone once the
    /// removals of both stored copies went through.
    private var kept: Named?
    /// Whether this run's record is owed to the file, and to the
    /// preferences copy: a write the Mac refused, not yet tried again with
    /// success.
    private var fileOwed = false
    private var copyOwed = false

    init(medium: any TopicStore, preference: any TopicStore) {
        self.medium = medium
        self.preference = preference
    }

    /// Whether an outstanding Unpair holds the item the slot read as
    /// `held`, by a reading of the record taken now (`Reading.holds`); an
    /// empty slot is held by none, so the record is not read for it.
    func holds(_ held: TopicStoreRead) -> Bool {
        if case .notFound = held { return false }
        return reading().holds(held)
    }

    /// The record as it stands now — this run's copy, the file and the
    /// preferences copy, in that order — for the slot's read, which takes it
    /// BEFORE it reads the item and decides by it alone: a key written, and
    /// the record removed, between the two reads then reads as itself, never
    /// as the item the record named.
    func reading() -> Reading {
        Reading(records: [locked { kept }, Self.stored(in: medium), Self.stored(in: preference)])
    }

    /// One reading of the record.
    struct Reading: Sendable {
        fileprivate let records: [Named?]

        /// Whether it holds the item the slot read as `held`: an empty slot
        /// is held by none; any other read is held by any one copy that names
        /// its item, that names none, or that cannot be read. A refused read
        /// is held by every copy (its item cannot be told).
        func holds(_ held: TopicStoreRead) -> Bool {
            if case .notFound = held { return false }
            let item = UnpairRecord.digest(of: held)
            return records.contains { named in
                guard let named else { return false }
                guard let recorded = named.item, let item else { return true }
                return recorded == item
            }
        }
    }

    /// Unpair, before the deletion: the record names `held`, here first,
    /// then in the file, then in the preferences copy, each write tried
    /// whatever the other answered. A refused write is owed for the run.
    func record(_ held: TopicStoreRead) {
        mutate {
            let named = Named(item: Self.digest(of: held))
            let text = Self.text(of: named)
            locked {
                kept = named
                fileOwed = true
                copyOwed = true
            }
            let fileWritten = medium.write(text)
            let copyWritten = preference.write(text)
            locked {
                fileOwed = !fileWritten
                copyOwed = !copyWritten
            }
        }
    }

    /// After a deletion went through, a key written over the item, or Try
    /// Again finding that the record holds nothing stored: nothing is owed
    /// any more; both stored copies are removed, each whatever the other
    /// answered, and this run's copy goes only when both went through. A
    /// copy the Mac keeps stands, here too.
    func clear() {
        mutate {
            locked {
                fileOwed = false
                copyOwed = false
            }
            let fileGone = medium.delete()
            let copyGone = preference.delete()
            guard fileGone, copyGone else { return }
            locked { kept = nil }
        }
    }

    /// Writes this run's record to each stored copy still owed; a write
    /// the Mac accepts ends that owing. Nothing is called when nothing is
    /// owed; nothing is removed, and this run's copy is left as it is.
    func writeOwed() {
        mutate {
            let (named, file, copy) = locked { (kept, fileOwed, copyOwed) }
            guard let named, file || copy else { return }
            let text = Self.text(of: named)
            if file, medium.write(text) { locked { fileOwed = false } }
            if copy, preference.write(text) { locked { copyOwed = false } }
        }
    }

    /// How this run's record stands: none, owed to its file, or with its
    /// file's write accepted (#343: the file's answer alone; the
    /// preferences copy is still written, tried again and read as a hold).
    /// No I/O.
    var standing: Standing {
        locked {
            guard kept != nil else { return .none }
            return fileOwed ? .unrecorded : .kept
        }
    }

    /// One stored copy: nil when there is none.
    private static func stored(in store: any TopicStore) -> Named? {
        switch store.read() {
        case .notFound: return nil
        case .found(let text): return named(from: text) ?? Named(item: nil)
        case .failed: return Named(item: nil)
        }
    }

    private func mutate(_ body: () -> Void) {
        mutation.lock()
        defer { mutation.unlock() }
        body()
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // MARK: - The stored text (pure, read strictly)

    /// The SHA-256 of the stored item's text; nil when there is no text (a
    /// refused read, or no item).
    static func digest(of held: TopicStoreRead) -> [UInt8]? {
        guard case .found(let text) = held else { return nil }
        return Array(SHA256.hash(data: Data(text.utf8)))
    }

    /// Two lines, each ending in a line feed:
    ///
    ///     napcat-unpair-v1
    ///     item:<64 lowercase hex digits, or "unknown">
    static func text(of named: Named) -> String {
        let item = named.item.map(ApprovalSigning.lowercaseHex) ?? unknownItem
        return header + "\n" + "item:" + item + "\n"
    }

    /// What `text` names, or nil for anything but exactly that form.
    static func named(from text: String) -> Named? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 3, lines[0] == header, lines[2].isEmpty, lines[1].hasPrefix("item:") else { return nil }
        let value = String(lines[1].dropFirst("item:".count))
        if value == unknownItem { return Named(item: nil) }
        guard let item = PairedKeyStore.bytes(fromLowercaseHex: value), item.count == SHA256.byteCount else { return nil }
        return Named(item: item)
    }
}

/// A small text file in the approvals folder, as a text item: the
/// outstanding-Unpair record's file and (#339) the pairing's live marker are
/// each one. Read as a regular file only, through no symlink and no larger
/// than `maxBytes`; written to a fresh file beside it and renamed over it;
/// removed by unlinking it. The folder is made, mode 0700, when missing; a
/// folder that is not a real directory of this user's takes no write.
struct UnpairRecordFile: TopicStore {
    static let fileName = "unpair-outstanding"
    /// #339: the pairing's live marker's file name.
    static let liveMarkerName = "napcat-pairing-live"
    /// The largest record read (a record is under 100 bytes).
    static let maxBytes = 256

    /// The app's file, in the approvals folder of the user's home as the
    /// user database names it (the seam's own rule). Referenced by the app's
    /// record only.
    static let approvalsFolder = UnpairRecordFile(path: SeamPaths.homeDirectory().map {
        $0 + "/" + SeamPaths.directoryRelativePath + "/" + fileName
    })

    /// #339: the pairing's live marker's file, in the same folder by the
    /// same rule. Referenced by the app's marker only.
    static let pairingLive = UnpairRecordFile(path: SeamPaths.homeDirectory().map {
        $0 + "/" + SeamPaths.directoryRelativePath + "/" + liveMarkerName
    })

    /// nil when the home could not be found: then every read fails and
    /// every write and removal is refused (fail-closed).
    let path: String?

    func read() -> TopicStoreRead {
        guard let path else { return .failed(status: -1) }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return errno == ENOENT ? .notFound : .failed(status: errno) }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= off_t(Self.maxBytes) else {
            return .failed(status: -1)
        }
        var buffer = [UInt8](repeating: 0, count: Self.maxBytes + 1)
        var total = 0
        while total < buffer.count {
            let got = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress! + total, $0.count - total) }
            if got < 0 && errno == EINTR { continue }
            guard got >= 0 else { return .failed(status: errno) }
            if got == 0 { break }
            total += got
        }
        guard total <= Self.maxBytes, let text = String(bytes: buffer[..<total], encoding: .utf8) else { return .failed(status: -1) }
        return .found(text)
    }

    func write(_ text: String) -> Bool {
        guard let path, let slash = path.lastIndex(of: "/"), Self.prepareFolder(String(path[..<slash])) else { return false }
        var template = Array((path + ".XXXXXX").utf8CString)
        let descriptor = mkostemp(&template, O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        let temporary = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        let bytes = Array(text.utf8)
        var written = 0
        while written < bytes.count {
            let wrote = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress! + written, $0.count - written) }
            if wrote < 0 && errno == EINTR { continue }
            guard wrote > 0 else { break }
            written += wrote
        }
        let synced = written == bytes.count && fsync(descriptor) == 0
        let closed = close(descriptor) == 0
        guard synced, closed, rename(temporary, path) == 0 else {
            unlink(temporary)
            return false
        }
        return true
    }

    func delete() -> Bool {
        guard let path else { return false }
        return unlink(path) == 0 || errno == ENOENT
    }

    /// The folder, made mode 0700 when missing (and any missing folder above
    /// it, with the default mode, as the seam makes them); true only for a
    /// real directory of this user's that nobody else can enter.
    static func prepareFolder(_ folder: String) -> Bool {
        guard makeMissingAncestors(of: folder) else { return false }
        if mkdir(folder, 0o700) != 0 && errno != EEXIST { return false }
        var info = stat()
        guard lstat(folder, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid() else { return false }
        return info.st_mode & 0o077 == 0 || chmod(folder, 0o700) == 0
    }

    /// Every missing folder above `path`, outermost first, like `mkdir -p`.
    static func makeMissingAncestors(of path: String) -> Bool {
        guard let slash = path.lastIndex(of: "/") else { return true }
        let parent = String(path[..<slash])
        guard !parent.isEmpty else { return true }
        var info = stat()
        if stat(parent, &info) == 0 { return info.st_mode & S_IFMT == S_IFDIR }
        guard errno == ENOENT, makeMissingAncestors(of: parent) else { return false }
        return mkdir(parent, 0o777) == 0 || errno == EEXIST
    }
}

/// #268: the record's second copy, as a text item — the record's own text
/// under one key of the app's own preferences
/// (`DefaultsKey.remoteApprovalsUnpairOutstanding`). Read from the app's own
/// persistent domain alone, never through the defaults search list, so a
/// launch argument, a managed, global or per-host value neither makes nor
/// ends a hold. No value there is no copy; a value that is not text, or is
/// longer than the record's file may be, is a failed read (which the record
/// counts as a copy naming none). A write counts only once the preferences
/// system answers that it took the write (`flush`) and the text reads back
/// from that domain; a removal only once it answers so and the value is
/// gone. With no domain, every read fails and every write and removal is
/// refused, touching nothing.
/// `@unchecked Sendable`: the defaults are thread-safe (Apple).
struct UnpairRecordPreference: TopicStore, @unchecked Sendable {
    /// The app's copy: the standard defaults over the app's own domain, its
    /// writes handed to the preferences system by `synchronize()`.
    /// Referenced by the app's record only.
    static let ownPreferences = UnpairRecordPreference(defaults: .standard, domain: Bundle.main.bundleIdentifier, flush: {
        UserDefaults.standard.synchronize()
    })

    let defaults: UserDefaults
    /// The app's own persistent domain (the bundle identifier); nil when it
    /// is unknown (fail-closed).
    let domain: String?
    /// Hands pending writes to the preferences system; true when it answers
    /// that it took them.
    let flush: @Sendable () -> Bool

    func read() -> TopicStoreRead {
        guard let domain else { return .failed(status: -1) }
        guard let stored = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsUnpairOutstanding] else {
            return .notFound
        }
        guard let text = stored as? String, text.utf8.count <= UnpairRecordFile.maxBytes else { return .failed(status: -1) }
        return .found(text)
    }

    func write(_ text: String) -> Bool {
        guard domain != nil else { return false }
        defaults.set(text, forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)
        return flush() && read() == .found(text)
    }

    func delete() -> Bool {
        guard domain != nil else { return false }
        defaults.removeObject(forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)
        return flush() && read() == .notFound
    }
}
