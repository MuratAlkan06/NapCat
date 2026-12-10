// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// #268: a record over one medium, its preferences copy a fresh in-memory
/// fake of its own (the one-medium tests of #247, unchanged).
extension UnpairRecord {
    convenience init(medium: any TopicStore) {
        self.init(medium: medium, preference: FakeTopicStore())
    }
}

/// #268: a scripted flush of the preferences — the preferences system's
/// answer set by the test, every call counted.
final class ScriptedFlush: @unchecked Sendable {
    private let lock = NSLock()
    private var saves = true
    private var calls = 0

    var count: Int { locked { calls } }
    func answer(_ saved: Bool) { locked { saves = saved } }
    func flush() -> Bool { locked { calls += 1; return saves } }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// #268: defaults that take no write and no removal (a preferences store
/// that does not keep what it is handed), over a suite of the test's own.
final class UnkeptDefaults: UserDefaults {
    override func set(_ value: Any?, forKey defaultName: String) {}
    override func removeObject(forKey defaultName: String) {}
}

/// #247: the outstanding-Unpair record — its text, read strictly; what it
/// holds; this run's copy beside the disk's — and its file, played in a
/// scratch folder of the test's own (never the approvals folder). #268: its
/// second stored copy, and the preferences store that keeps it, over a
/// defaults suite of the test's own (never the app's domain).
struct UnpairRecordTests {
    static let item = PairedKeyStore.text(of: PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                                          pairedAt: Date(timeIntervalSince1970: 1_800_000_000))!)
    static let other = "napcat-paired-v1\nkey:04\n"

    // MARK: - The text

    @Test func theRecordIsTwoFixedLines() {
        let digest = Array(SHA256.hash(data: Data(Self.item.utf8)))
        let named = UnpairRecord.Named(item: digest)
        #expect(UnpairRecord.text(of: named) == "napcat-unpair-v1\nitem:" + ApprovalSigning.lowercaseHex(digest) + "\n")
        #expect(UnpairRecord.named(from: UnpairRecord.text(of: named)) == named)
        #expect(UnpairRecord.text(of: UnpairRecord.Named(item: nil)) == "napcat-unpair-v1\nitem:unknown\n")
        #expect(UnpairRecord.named(from: "napcat-unpair-v1\nitem:unknown\n") == UnpairRecord.Named(item: nil))
        #expect(UnpairRecord.digest(of: .found(Self.item)) == digest)
        #expect(UnpairRecord.digest(of: .failed(status: -25308)) == nil && UnpairRecord.digest(of: .notFound) == nil)
    }

    @Test func anythingButThatFormIsNoRecordsForm() {
        let good = UnpairRecord.text(of: UnpairRecord.Named(item: Array(SHA256.hash(data: Data(Self.item.utf8)))))
        let hex = String(good.dropFirst("napcat-unpair-v1\nitem:".count).dropLast())
        let swaps: [(String, String)] = [
            ("another header", good.replacingOccurrences(of: "napcat-unpair-v1", with: "napcat-unpair-v2")),
            ("no final line feed", String(good.dropLast())),
            ("an extra line", good + "note:x\n"),
            ("CRLF", good.replacingOccurrences(of: "\n", with: "\r\n")),
            ("uppercase hex", good.replacingOccurrences(of: hex, with: hex.uppercased())),
            ("a short digest", good.replacingOccurrences(of: hex, with: String(hex.dropLast(2)))),
            ("another label", good.replacingOccurrences(of: "item:", with: "key:")),
            ("Unknown", "napcat-unpair-v1\nitem:Unknown\n"),
            ("empty", ""),
        ]
        for (name, text) in swaps {
            #expect(text != good, "\(name) did not apply")
            #expect(UnpairRecord.named(from: text) == nil, "\(name) read as a record")
        }
    }

    // MARK: - What it holds

    /// A record names the item; another item is held by none, an empty slot
    /// by none, a refused read by every record. A record that names none,
    /// or that cannot be read, holds every item.
    @Test func whatARecordHolds() {
        let medium = FakeTopicStore()
        let record = UnpairRecord(medium: medium)
        #expect(!record.holds(.found(Self.item)) && !record.holds(.failed(status: -25308)), "no record holds nothing")
        record.record(.found(Self.item))
        #expect(record.holds(.found(Self.item)) && record.holds(.failed(status: -25308)))
        #expect(!record.holds(.found(Self.other)) && !record.holds(.notFound))
        record.record(.failed(status: -25308))
        #expect(record.holds(.found(Self.other)) && !record.holds(.notFound), "it names none: every item")

        for unreadable in [TopicStoreRead.found("junk"), .failed(status: 13)] {
            let disk = FakeTopicStore()
            disk.setReadAnswer(unreadable)
            #expect(UnpairRecord(medium: disk).holds(.found(Self.item)), "\(unreadable)")
        }
    }

    /// This run keeps its record from before the write: a record whose
    /// file write the Mac refused still holds here, by this run's own copy;
    /// one the file would not remove still holds here too.
    @Test func thisRunsCopyStandsBesideTheDisks() {
        let medium = FakeTopicStore()
        medium.setFailWrites(true)
        let record = UnpairRecord(medium: medium)
        record.record(.found(Self.item))
        #expect(medium.storedValue == nil && record.holds(.found(Self.item)), "the file refused it; this run keeps it")
        #expect(medium.read() == .notFound, "vacuity: the file holds no record, so the hold is this run's own copy")

        medium.setFailWrites(false)
        record.record(.found(Self.item))
        medium.setFailDeletes(true)
        record.clear()
        #expect(medium.storedValue != nil && record.holds(.found(Self.item)), "a removal the file refused ends nothing")
        medium.setFailDeletes(false)
        record.clear()
        #expect(medium.storedValue == nil && !record.holds(.found(Self.item)))
    }

    /// A reading is the record as it stood when it was taken (the slot's
    /// read takes one before it reads the item): a removal after it ends
    /// nothing for that reading; a reading taken after sees the removal.
    @Test func aReadingIsTheRecordAsItStoodWhenTaken() {
        let medium = FakeTopicStore()
        let record = UnpairRecord(medium: medium)
        record.record(.found(Self.item))
        let before = record.reading()
        record.clear()
        #expect(medium.storedValue == nil && !record.holds(.found(Self.item)), "vacuity: the record is gone")
        #expect(before.holds(.found(Self.item)) && before.holds(.failed(status: -25308)))
        #expect(!before.holds(.found(Self.other)) && !before.holds(.notFound))
        #expect(!record.reading().holds(.found(Self.item)) && !record.reading().holds(.failed(status: -25308)))
    }

    // MARK: - The file (in a scratch folder)

    /// A scratch home for one test: `<scratch>/approvals/unpair-outstanding`,
    /// its folder not yet made. Every mode is restored before it is removed.
    static func withScratch(_ body: (_ folder: String, _ file: UnpairRecordFile) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("napcat-unpair-" + UUID().uuidString.prefix(8).lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let folder = root.appendingPathComponent("approvals").path
        defer {
            chmod(folder, 0o700)
            try? FileManager.default.removeItem(at: root)
        }
        try body(folder, UnpairRecordFile(path: folder + "/" + UnpairRecordFile.fileName))
    }

    @Test func theFileIsWrittenReadAndRemoved() throws {
        try Self.withScratch { folder, file in
            #expect(file.read() == .notFound, "no folder yet: no record")
            #expect(file.delete(), "removing nothing is done")
            #expect(file.write("napcat-unpair-v1\nitem:unknown\n"))
            #expect(file.read() == .found("napcat-unpair-v1\nitem:unknown\n"))
            var info = stat()
            #expect(lstat(folder, &info) == 0 && info.st_mode & 0o777 == 0o700, "the folder is made, 0700")
            #expect(lstat(file.path!, &info) == 0 && info.st_mode & 0o777 == 0o600, "the record is 0600")
            #expect(file.write("second\n") && file.read() == .found("second\n"), "replaced whole")
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder)
            #expect(leftovers == [UnpairRecordFile.fileName], "no temporary file is left: \(leftovers)")
            #expect(file.delete() && file.read() == .notFound)
        }
    }

    /// Fail-closed reads: anything at the path but a small regular file of
    /// UTF-8 text is a failed read (which the record counts as one naming
    /// none), never "no record".
    @Test func anythingButASmallRegularTextFileIsAFailedRead() throws {
        let plants: [(String, (String, String) throws -> Void)] = [
            ("a symlink", { folder, path in
                try "napcat-unpair-v1\nitem:unknown\n".write(toFile: folder + "/target", atomically: true, encoding: .utf8)
                try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: folder + "/target")
            }),
            ("a folder", { _, path in try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false) }),
            ("too large", { _, path in
                try String(repeating: "x", count: UnpairRecordFile.maxBytes + 1).write(toFile: path, atomically: true, encoding: .utf8)
            }),
            ("not UTF-8", { _, path in try Data([0xff, 0xfe, 0x0a]).write(to: URL(fileURLWithPath: path)) }),
            ("unreadable", { _, path in
                try "x".write(toFile: path, atomically: true, encoding: .utf8)
                chmod(path, 0o000)
            }),
        ]
        for (name, plant) in plants {
            try Self.withScratch { folder, file in
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
                try plant(folder, file.path!)
                guard case .failed = file.read() else {
                    Issue.record("\(name): \(file.read())")
                    return
                }
                #expect(UnpairRecord(medium: file).holds(.found(Self.item)), "\(name): the record holds the item")
                chmod(file.path!, 0o600)
            }
        }
        #expect(UnpairRecordFile(path: nil).read() == .failed(status: -1), "no home: a failed read")
        #expect(!UnpairRecordFile(path: nil).write("x") && !UnpairRecordFile(path: nil).delete())
    }

    /// A folder that takes no file refuses the write (and the record, kept
    /// for this run, still holds); a folder that is a symlink, or open to
    /// others, takes no write through it as it is.
    @Test func aWriteTheFolderRefusesIsRefused() throws {
        try Self.withScratch { folder, file in
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            chmod(folder, 0o500)
            #expect(file.read() == .notFound && !file.write("x"), "a read-only folder")
            let record = UnpairRecord(medium: file)
            record.record(.found(Self.item))
            #expect(record.holds(.found(Self.item)) && !UnpairRecord(medium: file).holds(.found(Self.item)))
        }
        try Self.withScratch { folder, file in
            let elsewhere = folder + "-elsewhere"
            try FileManager.default.createDirectory(atPath: elsewhere, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(atPath: folder, withDestinationPath: elsewhere)
            #expect(!file.write("x"), "a symlinked folder")
            #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere).isEmpty)
        }
        try Self.withScratch { folder, file in
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            chmod(folder, 0o755)
            #expect(file.write("x"))
            var info = stat()
            #expect(lstat(folder, &info) == 0 && info.st_mode & 0o777 == 0o700, "tightened to 0700 first")
        }
    }

    // MARK: - #268: two stored copies

    /// The record's text for `item` (a stored item's text).
    static func text(naming item: String) -> String {
        UnpairRecord.text(of: UnpairRecord.Named(item: UnpairRecord.digest(of: .found(item))))
    }

    static let third = "napcat-paired-v1\nkey:05\n"

    /// Every call a store took: reads, writes and deletes.
    static func calls(_ stores: FakeTopicStore...) -> Int {
        stores.reduce(0) { $0 + $1.readCount + $1.writeCount + $1.deleteCount }
    }

    /// Unpair writes the same text to the file, then to the preferences
    /// copy; with both accepted, nothing is owed and a try again calls
    /// nothing.
    @Test func bothCopiesTakeTheRecordsTextFileFirst() {
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        let order = OrderLog()
        file.setObserver { order.append("file." + $0) }
        copy.setObserver { order.append("copy." + $0) }
        let record = UnpairRecord(medium: file, preference: copy)
        #expect(record.standing == .none, "no record yet")
        record.record(.found(Self.item))
        let text = Self.text(naming: Self.item)
        #expect(file.storedValue == text && copy.storedValue == text, "the same two lines in each")
        #expect(order.all == ["file.write", "copy.write"], "\(order.all)")
        #expect(record.standing == .kept)
        record.writeOwed()
        #expect(order.all == ["file.write", "copy.write"], "nothing owed: nothing called")
    }

    /// After a relaunch, either stored copy alone holds the item it names
    /// and a refused read; it holds no other item and no empty slot.
    @Test func eitherCopyAloneHoldsAfterARelaunch() {
        for fileOnly in [true, false] {
            let text = Self.text(naming: Self.item)
            let file = FakeTopicStore(fileOnly ? text : nil)
            let copy = FakeTopicStore(fileOnly ? nil : text)
            let relaunch = UnpairRecord(medium: file, preference: copy)
            #expect(relaunch.holds(.found(Self.item)) && relaunch.holds(.failed(status: -25308)), "file only \(fileOnly)")
            #expect(!relaunch.holds(.found(Self.other)) && !relaunch.holds(.notFound), "file only \(fileOnly)")
            #expect(relaunch.standing == .none, "file only \(fileOnly): a relaunch made no record")
        }
    }

    /// Both writes refused: this run holds the item; the record is owed to
    /// both stored copies, and a try again tries each once more.
    @Test func bothWritesRefusedAreOwedAndTriedAgain() {
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        file.setFailWrites(true)
        copy.setFailWrites(true)
        let record = UnpairRecord(medium: file, preference: copy)
        record.record(.found(Self.item))
        #expect(record.holds(.found(Self.item)) && record.standing == .unrecorded)
        #expect(file.writeCount == 1 && copy.writeCount == 1)
        record.writeOwed()
        #expect(file.writeCount == 2 && copy.writeCount == 2, "each tried once more")
        #expect(record.standing == .unrecorded && file.storedValue == nil && copy.storedValue == nil)
    }

    /// One write refused: a relaunch holds by the other copy; the record's
    /// standing follows its file (#343): `unrecorded` while the file's
    /// write is owed, `kept` once it is accepted. Once the Mac takes it, a
    /// try again writes the record's own text to that copy once and leaves
    /// the other alone; then nothing is owed and a try again calls nothing.
    @Test func aCopyTheMacRefusedIsWrittenOnceItIsTaken() {
        for fileRefused in [true, false] {
            let file = FakeTopicStore()
            let copy = FakeTopicStore()
            let refusing = fileRefused ? file : copy
            let other = fileRefused ? copy : file
            refusing.setFailWrites(true)
            let record = UnpairRecord(medium: file, preference: copy)
            record.record(.found(Self.item))
            #expect(record.standing == (fileRefused ? .unrecorded : .kept), "file refused \(fileRefused)")
            #expect(UnpairRecord(medium: file, preference: copy).holds(.found(Self.item)),
                    "file refused \(fileRefused): a relaunch holds by the other copy")
            record.writeOwed()
            #expect(refusing.writeCount == 2 && other.writeCount == 1, "file refused \(fileRefused): still refused, tried again")
            refusing.setFailWrites(false)
            record.writeOwed()
            #expect(refusing.storedValue == Self.text(naming: Self.item), "file refused \(fileRefused): its exact text")
            #expect(refusing.writeCount == 3 && other.writeCount == 1, "file refused \(fileRefused): once, the other untouched")
            let before = Self.calls(file, copy)
            record.writeOwed()
            #expect(Self.calls(file, copy) == before && record.standing == .kept, "file refused \(fileRefused): nothing owed")
        }
    }

    /// #343: the standing follows the file's write alone. The file refused
    /// and the preferences copy taken is `unrecorded`; the file taken and
    /// the copy refused is `kept`; no record is `none`. Both copies are
    /// written, and the refused one tried again, either way.
    @Test func theStandingFollowsTheFilesWriteAlone() {
        for fileRefused in [true, false] {
            let file = FakeTopicStore()
            let copy = FakeTopicStore()
            let refusing = fileRefused ? file : copy
            let taking = fileRefused ? copy : file
            refusing.setFailWrites(true)
            let record = UnpairRecord(medium: file, preference: copy)
            #expect(record.standing == .none, "file refused \(fileRefused): no record")
            record.record(.found(Self.item))
            #expect(taking.storedValue == Self.text(naming: Self.item), "file refused \(fileRefused): vacuity: the other one taken")
            #expect(record.standing == (fileRefused ? .unrecorded : .kept), "file refused \(fileRefused)")
            record.writeOwed()
            #expect(refusing.writeCount == 2 && taking.writeCount == 1, "file refused \(fileRefused): the refused one tried again")
            #expect(record.standing == (fileRefused ? .unrecorded : .kept), "file refused \(fileRefused): as before")
        }
    }

    /// A relaunched NapCat made no record: whatever copy stands, it owes
    /// nothing and writes nothing — no copy is made from the other.
    @Test func aRelaunchOwesNothingAndCopiesNothing() {
        let text = Self.text(naming: Self.item)
        for (fileText, copyText) in [(nil, nil), (text, nil), (nil, text)] as [(String?, String?)] {
            let file = FakeTopicStore(fileText)
            let copy = FakeTopicStore(copyText)
            let relaunch = UnpairRecord(medium: file, preference: copy)
            #expect(relaunch.standing == .none)
            relaunch.writeOwed()
            #expect(file.writeCount == 0 && copy.writeCount == 0, "nothing written")
            #expect(file.storedValue == fileText && copy.storedValue == copyText, "no copy made from the other")
        }
    }

    /// A clear tries both removals, each whatever the other answered; this
    /// run's copy goes only when both went through, so a copy the Mac keeps
    /// stands here too. Once the Mac lets it go, both are gone.
    @Test func aClearRemovesBothCopiesAndThisRunsOnlyWhenBothWent() {
        for fileRefuses in [true, false] {
            let file = FakeTopicStore()
            let copy = FakeTopicStore()
            let record = UnpairRecord(medium: file, preference: copy)
            record.record(.found(Self.item))
            let refusing = fileRefuses ? file : copy
            let other = fileRefuses ? copy : file
            refusing.setFailDeletes(true)
            record.clear()
            #expect(other.deleteCount == 1 && other.storedValue == nil, "file refuses \(fileRefuses): the other removal is made")
            #expect(refusing.storedValue != nil && record.standing == .kept, "file refuses \(fileRefuses): this run still holds")
            refusing.replaceValue(nil)
            #expect(record.holds(.found(Self.item)), "file refuses \(fileRefuses): this run's copy holds by itself")
            refusing.replaceValue(Self.text(naming: Self.item))
            refusing.setFailDeletes(false)
            record.clear()
            #expect(file.storedValue == nil && copy.storedValue == nil, "file refuses \(fileRefuses)")
            #expect(record.standing == .none && !record.holds(.found(Self.item)), "file refuses \(fileRefuses)")
        }
    }

    /// A clear ends every owing from its first line: after it, a try again
    /// writes nothing, whether the removals went through or one was
    /// refused (this run's copy then stands, owed to no store).
    @Test func aClearEndsWhatIsOwed() {
        for removalRefused in [false, true] {
            let file = FakeTopicStore()
            let copy = FakeTopicStore()
            file.setFailWrites(true)
            copy.setFailWrites(true)
            let record = UnpairRecord(medium: file, preference: copy)
            record.record(.found(Self.item))
            #expect(record.standing == .unrecorded, "vacuity: owed by both")
            file.setFailDeletes(removalRefused)
            record.clear()
            #expect(record.standing == (removalRefused ? .kept : .none), "removal refused \(removalRefused)")
            file.setFailWrites(false)
            copy.setFailWrites(false)
            record.writeOwed()
            #expect(file.writeCount == 1 && copy.writeCount == 1, "removal refused \(removalRefused): nothing written after a clear")
            #expect(file.storedValue == nil && copy.storedValue == nil, "removal refused \(removalRefused)")
        }
    }

    /// Copies that disagree each hold their own: two items named, both are
    /// held and a third is not; a copy that is junk, cannot be read or names
    /// none holds whatever is stored; and a copy absent, naming another item
    /// or removed later ends nothing the other holds. Nothing reconciles:
    /// no copy is written or removed for what the other holds.
    @Test func eachCopyHoldsWhatItNamesAndNothingReconciles() {
        let a = Self.text(naming: Self.item)
        let b = Self.text(naming: Self.other)
        for swapped in [false, true] {
            let file = FakeTopicStore(swapped ? b : a)
            let copy = FakeTopicStore(swapped ? a : b)
            let record = UnpairRecord(medium: file, preference: copy)
            #expect(record.holds(.found(Self.item)) && record.holds(.found(Self.other)), "swapped \(swapped)")
            #expect(!record.holds(.found(Self.third)), "swapped \(swapped): no third item")
            record.writeOwed()
            #expect(file.writeCount + file.deleteCount + copy.writeCount + copy.deleteCount == 0, "swapped \(swapped): nothing reconciles")

            for odd in [TopicStoreRead.found("junk"), .failed(status: 13), .found(UnpairRecord.text(of: UnpairRecord.Named(item: nil)))] {
                let named = FakeTopicStore(a)
                let strange = FakeTopicStore()
                strange.setReadAnswer(odd)
                let held = swapped ? UnpairRecord(medium: strange, preference: named) : UnpairRecord(medium: named, preference: strange)
                #expect(held.holds(.found(Self.third)) && held.holds(.found(Self.item)), "swapped \(swapped): \(odd) holds any item")
                #expect(!held.holds(.notFound), "swapped \(swapped): \(odd): no empty slot")
            }

            for otherCopy in ["absent", "naming another item", "removed later"] {
                let named = FakeTopicStore(a)
                let second = FakeTopicStore(otherCopy == "absent" ? nil : b)
                let held = swapped ? UnpairRecord(medium: second, preference: named) : UnpairRecord(medium: named, preference: second)
                if otherCopy == "removed later" { second.replaceValue(nil) }
                #expect(held.holds(.found(Self.item)), "swapped \(swapped): the other copy \(otherCopy)")
            }
        }
    }

    // MARK: - #268: the preferences store (a suite of the test's own)

    /// A defaults suite of the test's own, removed after it.
    static func withSuite(_ body: (UserDefaults, String) throws -> Void) throws {
        let suite = "unpair-copy-tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults, suite)
    }

    /// The copy is read from the own domain alone: no value is no copy;
    /// text is the copy; any other value — data, a number, a Bool, an array,
    /// text longer than the file may be — is a failed read, which holds
    /// whatever is stored; a registered default alone is no copy. With no
    /// domain, every read fails and nothing is written or removed.
    @Test func theCopyIsReadFromTheOwnDomainAloneAndStrictly() throws {
        try Self.withSuite { defaults, suite in
            let flushed = ScriptedFlush()
            let store = UnpairRecordPreference(defaults: defaults, domain: suite, flush: { flushed.flush() })
            let key: String = DefaultsKey.remoteApprovalsUnpairOutstanding
            let text = Self.text(naming: Self.item)
            #expect(store.read() == .notFound, "unset: no copy")
            defaults.set(text, forKey: key)
            #expect(store.read() == .found(text))
            let values: [(String, Any)] = [("data", Data(text.utf8)), ("a number", 7), ("a Bool", true), ("an array", [text]),
                                           ("text too long", String(repeating: "x", count: UnpairRecordFile.maxBytes + 1))]
            for (name, value) in values {
                defaults.set(value, forKey: key)
                guard case .failed = store.read() else {
                    Issue.record("\(name): \(store.read())")
                    continue
                }
                #expect(UnpairRecord(medium: FakeTopicStore(), preference: store).holds(.found(Self.third)), "\(name): holds any item")
            }
            defaults.set(String(repeating: "x", count: UnpairRecordFile.maxBytes), forKey: key)
            #expect(store.read() == .found(String(repeating: "x", count: UnpairRecordFile.maxBytes)), "the longest text read")
            defaults.removeObject(forKey: key)
            defaults.register(defaults: [key: text])
            #expect(defaults.string(forKey: key) == text, "vacuity: the search list holds it")
            #expect(store.read() == .notFound, "a registered default alone is no copy")

            let noDomain = UnpairRecordPreference(defaults: defaults, domain: nil, flush: { flushed.flush() })
            #expect(noDomain.read() == .failed(status: -1))
            #expect(!noDomain.write(text), "no domain: no write")
            #expect(defaults.persistentDomain(forName: suite)?[key] == nil, "nothing set")
            defaults.set(text, forKey: key)
            #expect(!noDomain.delete(), "no domain: no removal")
            #expect(defaults.persistentDomain(forName: suite)?[key] as? String == text, "nothing removed")
            #expect(flushed.count == 0, "no domain: nothing flushed")
        }
    }

    /// A write sets the one key, flushes once, and counts only when the
    /// preferences system answers that it took the write and the text reads
    /// back; a removal counts only when it answers so and the value is gone
    /// (removing nothing is done). A store that keeps nothing it is handed
    /// refuses both.
    @Test func aWriteCountsOnceThePreferencesTakeItAndItReadsBack() throws {
        try Self.withSuite { defaults, suite in
            let flushed = ScriptedFlush()
            let store = UnpairRecordPreference(defaults: defaults, domain: suite, flush: { flushed.flush() })
            let key: String = DefaultsKey.remoteApprovalsUnpairOutstanding
            let text = Self.text(naming: Self.item)
            #expect(store.delete() && flushed.count == 1, "removing nothing is done")
            #expect(store.write(text) && flushed.count == 2, "one flush a write")
            let domain = defaults.persistentDomain(forName: suite) ?? [:]
            #expect(Array(domain.keys) == [key] && domain[key] as? String == text, "this key alone: \(domain.keys)")
            flushed.answer(false)
            #expect(!store.write(Self.text(naming: Self.other)), "not taken: not kept")
            #expect(!store.delete(), "not taken: not gone")
            flushed.answer(true)
            #expect(store.delete() && store.read() == .notFound && flushed.count == 5)
        }
        try Self.withSuite { _, suite in
            let unkept = try #require(UnkeptDefaults(suiteName: suite))
            let store = UnpairRecordPreference(defaults: unkept, domain: suite, flush: { true })
            #expect(!store.write(Self.text(naming: Self.item)), "taken but not read back: not kept")
            #expect(store.read() == .notFound)
            UserDefaults(suiteName: suite)?.set(Self.text(naming: Self.item), forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)
            #expect(store.read() != .notFound, "vacuity: a copy stands")
            #expect(!store.delete(), "taken but still there: not gone")
        }
    }

    /// The real flush (`synchronize()`), on the test's own suite: it answers
    /// true, and a write and a removal over it count.
    @Test func aRealFlushOfTheTestsOwnSuiteAnswersTrue() throws {
        try Self.withSuite { defaults, suite in
            let store = UnpairRecordPreference(defaults: defaults, domain: suite, flush: {
                UserDefaults(suiteName: suite)?.synchronize() ?? false
            })
            #expect(store.write(Self.text(naming: Self.item)), "written, flushed and read back")
            #expect(defaults.synchronize(), "the flush answers true")
            #expect(store.delete() && store.read() == .notFound)
        }
    }
}
