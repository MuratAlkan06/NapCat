// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// #247: a text item over a fake that runs a step, once, right after a read
/// through any store sharing that step has returned — what lands between the
/// slot's two reads (the record's and the item's), whichever comes first.
final class InterleavingTopicStore: TopicStore, @unchecked Sendable {
    /// The step, shared by the stores it is handed to.
    final class Step: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: (() -> Void)?
        private var done = false

        /// `body` runs once, right after the next read returns.
        func arm(_ body: @escaping () -> Void) { locked { pending = body } }
        var ran: Bool { locked { done } }

        fileprivate func afterRead() {
            let body: (() -> Void)? = locked {
                defer { pending = nil }
                if pending != nil { done = true }
                return pending
            }
            body?()
        }

        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }
    }

    private let inner: FakeTopicStore
    private let step: Step

    init(_ inner: FakeTopicStore, step: Step) {
        self.inner = inner
        self.step = step
    }

    func read() -> TopicStoreRead {
        let answer = inner.read()
        step.afterRead()
        return answer
    }

    func write(_ topic: String) -> Bool { inner.write(topic) }
    func delete() -> Bool { inner.delete() }
}

/// F4 slice S-PAIR-C1 (#168): the one paired-phone slot. The real keychain
/// store's logic runs against `RecordingKeychainCalls` (never the keychain);
/// the slot's own logic against `FakeTopicStore`. One item, this Mac only,
/// never synchronized; a pairing replaces it whole; Unpair deletes it; a
/// stored text not exactly this build's form reads as unreadable, never as a
/// key.
struct PairedKeyStoreTests {
    static let key = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
    static let otherKey = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
    static let pairedAt = Date(timeIntervalSince1970: 1_800_000_000.75)

    static func phone(_ key: [UInt8] = key, at date: Date = pairedAt) throws -> PairedPhone {
        try #require(PairedPhone(publicKey: key, pairedAt: date))
    }

    // MARK: - The paired phone

    @Test func aPairedPhoneIsItsKeyItsCodeAndAWholeSecond() throws {
        let phone = try Self.phone()
        #expect(phone.publicKey == Self.key)
        #expect(phone.fingerprint == PairingFingerprint(digest: Array(SHA256.hash(data: Self.key))))
        #expect(phone.pairedAt == Date(timeIntervalSince1970: 1_800_000_000), "whole seconds")
        #expect(PairedPhone(publicKey: Array(Self.key.dropLast()), pairedAt: Self.pairedAt) == nil)
        #expect(PairedPhone(publicKey: [0x04] + Array(repeating: 0xab, count: 64), pairedAt: Self.pairedAt) == nil, "no curve point")
        #expect(PairedPhone(publicKey: Self.key, pairedAt: Date(timeIntervalSince1970: -1)) == nil)
    }

    // MARK: - The stored text

    @Test func theStoredTextIsFourFixedLines() throws {
        let phone = try Self.phone()
        let text = PairedKeyStore.text(of: phone)
        #expect(text == "napcat-paired-v1\nkey:\(ApprovalSigning.lowercaseHex(Self.key))\n"
                + "fingerprint:\(phone.fingerprint.lowercaseHex)\npaired:1800000000\n")
        #expect(PairedKeyStore.phone(from: text) == phone)
    }

    @Test func anythingButThatFormIsUnreadable() throws {
        let phone = try Self.phone()
        let good = PairedKeyStore.text(of: phone)
        let other = try Self.phone(Self.otherKey)
        let swaps: [(String, String)] = [
            ("another header", good.replacingOccurrences(of: "napcat-paired-v1", with: "napcat-paired-v2")),
            ("no final line feed", String(good.dropLast())),
            ("an extra line", good + "note:x\n"),
            ("CRLF", good.replacingOccurrences(of: "\n", with: "\r\n")),
            ("uppercase key hex", good.replacingOccurrences(of: ApprovalSigning.lowercaseHex(Self.key),
                                                            with: ApprovalSigning.lowercaseHex(Self.key).uppercased())),
            ("an odd key", good.replacingOccurrences(of: "key:04", with: "key:4")),
            ("a code not the key's", good.replacingOccurrences(of: phone.fingerprint.lowercaseHex, with: other.fingerprint.lowercaseHex)),
            ("a leading zero", good.replacingOccurrences(of: "paired:1800000000", with: "paired:01800000000")),
            ("a negative time", good.replacingOccurrences(of: "paired:1800000000", with: "paired:-1")),
            ("a fractional time", good.replacingOccurrences(of: "paired:1800000000", with: "paired:1800000000.5")),
            ("lines reordered", good.replacingOccurrences(of: "key:", with: "kez:")),
            ("empty", ""),
        ]
        for (name, text) in swaps {
            #expect(text != good, "\(name) did not apply")
            #expect(PairedKeyStore.phone(from: text) == nil, "\(name) read as a pairing")
        }
    }

    // MARK: - The slot over a store

    @Test func theSlotReadsCommitsAndUnpairs() throws {
        let items = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()))
        #expect(store.read() == .notPaired)
        let first = try Self.phone()
        #expect(store.commit(first))
        #expect(store.read() == .paired(first))
        // Re-pair replaces the one slot in one write.
        let second = try Self.phone(Self.otherKey)
        #expect(store.commit(second))
        #expect(store.read() == .paired(second) && items.writeCount == 2)
        #expect(store.unpair())
        #expect(store.read() == .notPaired)
        #expect(store.unpair(), "unpairing nothing is done")
    }

    @Test func aFailedCommitLeavesTheSlotAsItWas() throws {
        let items = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()))
        let first = try Self.phone()
        #expect(store.commit(first))
        items.setFailWrites(true)
        #expect(!store.commit(try Self.phone(Self.otherKey)))
        #expect(store.read() == .paired(first), "the old key stays committed")
    }

    @Test func aKeychainThatRefusesOrHoldsJunkReadsUnreadable() {
        let items = FakeTopicStore("not a pairing")
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()))
        #expect(store.read() == .unreadable)
        items.setReadAnswer(.failed(status: errSecUserCanceled))
        #expect(store.read() == .unreadable)
        items.setReadAnswer(.notFound)
        #expect(store.read() == .notPaired)
    }

    // MARK: - #247: an Unpair that has not gone through

    /// Unpair records the item it is asked to remove BEFORE the keychain is
    /// asked to delete it; a refused deletion leaves the record, and the slot
    /// reads the Unpair as outstanding whatever the item holds; the record
    /// goes only after a deletion that went through.
    @Test func unpairRecordsTheItemBeforeTheDeletionAndKeepsItWhileRefused() throws {
        let items = FakeTopicStore()
        let medium = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: medium))
        let phone = try Self.phone()
        #expect(store.commit(phone))
        var calls: [String] = []
        items.setObserver { calls.append("keychain." + $0) }
        medium.setObserver { calls.append("record." + $0) }
        items.setFailDeletes(true)
        #expect(!store.unpair())
        #expect(calls == ["keychain.read", "record.write", "keychain.delete"], "\(calls)")
        let digest = ApprovalSigning.lowercaseHex(Array(SHA256.hash(data: Data(PairedKeyStore.text(of: phone).utf8))))
        #expect(medium.storedValue == "napcat-unpair-v1\nitem:" + digest + "\n", "the record names the item by its digest")
        #expect(store.read() == .unpairOutstanding && items.storedValue == PairedKeyStore.text(of: phone))

        calls.removeAll()
        items.setFailDeletes(false)
        #expect(store.unpair())
        #expect(calls.filter { $0.hasSuffix(".delete") } == ["keychain.delete", "record.delete"], "\(calls)")
        #expect(medium.storedValue == nil && store.read() == .notPaired)
    }

    /// A key written replaces whatever the record named, so the record goes
    /// after it — never before, and not when the write is refused.
    @Test func aNewKeyWrittenEndsAnOutstandingUnpair() throws {
        let items = FakeTopicStore()
        let medium = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: medium))
        #expect(store.commit(try Self.phone()))
        items.setFailDeletes(true)
        #expect(!store.unpair())
        items.setFailWrites(true)
        #expect(!store.commit(try Self.phone(Self.otherKey)))
        #expect(medium.storedValue != nil && store.read() == .unpairOutstanding, "a refused write ends nothing")
        items.setFailWrites(false)
        let second = try Self.phone(Self.otherKey)
        #expect(store.commit(second))
        #expect(medium.storedValue == nil && store.read() == .paired(second))
    }

    /// The record names the item it was asked to remove: an item written
    /// since — the record's own removal refused, so it still names the old
    /// one — reads as the pairing, and Try Again leaves it alone (and drops
    /// the record, which holds nothing stored).
    @Test func tryAgainDeletesOnlyTheItemTheRecordNames() throws {
        let items = FakeTopicStore()
        let medium = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: medium))
        #expect(store.commit(try Self.phone()))
        items.setFailDeletes(true)
        #expect(!store.unpair())
        medium.setFailDeletes(true)
        let second = try Self.phone(Self.otherKey)
        #expect(store.commit(second))
        #expect(medium.storedValue != nil, "vacuity: the record still names the first key")
        #expect(store.read() == .paired(second), "the item written since is the pairing")
        items.setFailDeletes(false)
        medium.setFailDeletes(false)
        #expect(store.retryUnpair())
        #expect(items.deleteCount == 1 && store.read() == .paired(second) && medium.storedValue == nil)
    }

    /// An Unpair run while the keychain refused the read cannot name the
    /// item: its record names none, so it holds whatever is stored, until a
    /// deletion goes through. An empty slot is held by no record.
    @Test func aRecordNamingNoItemHoldsWhateverIsStored() throws {
        let items = FakeTopicStore()
        let medium = FakeTopicStore()
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: medium))
        let phone = try Self.phone()
        #expect(store.commit(phone))
        items.setReadAnswer(.failed(status: errSecInteractionNotAllowed))
        items.setFailDeletes(true)
        #expect(!store.unpair())
        #expect(medium.storedValue == "napcat-unpair-v1\nitem:unknown\n")
        items.setReadAnswer(nil)
        #expect(store.read() == .unpairOutstanding, "the item reads again, and the record holds it")
        items.replaceValue(PairedKeyStore.text(of: try Self.phone(Self.otherKey)))
        #expect(store.read() == .unpairOutstanding, "whatever the item holds")
        items.replaceValue(nil)
        #expect(store.read() == .notPaired, "an empty slot is held by none")
    }

    /// The slot reads the record before the stored key, and that one
    /// reading decides: a new key committed in full between the two reads
    /// (written, and the record removed) reads as itself, and the key the
    /// outstanding Unpair named never reads as paired — in this run, and
    /// after a relaunch (the disk's record alone).
    @Test func aKeyCommittedBetweenTheTwoReadsNeverPairsTheOldItem() throws {
        for relaunch in [false, true] {
            let stored = FakeTopicStore()
            let disk = FakeTopicStore()
            let step = InterleavingTopicStore.Step()
            let items = InterleavingTopicStore(stored, step: step)
            let medium = InterleavingTopicStore(disk, step: step)
            let record = UnpairRecord(medium: medium)
            let old = try Self.phone()
            #expect(PairedKeyStore(items: items, unpairs: record).commit(old))
            stored.setFailDeletes(true)
            #expect(!PairedKeyStore(items: items, unpairs: record).unpair())
            let slot = PairedKeyStore(items: items, unpairs: relaunch ? UnpairRecord(medium: medium) : record)
            #expect(slot.read() == .unpairOutstanding, "relaunch \(relaunch): vacuity: the Unpair is outstanding")

            let new = try Self.phone(Self.otherKey)
            var committed = false
            step.arm { committed = slot.commit(new) }
            let reading = slot.read()
            #expect(step.ran && committed && stored.storedValue == PairedKeyStore.text(of: new) && disk.storedValue == nil,
                    "relaunch \(relaunch): vacuity: a commit went through in full between the two reads")
            #expect(reading != .paired(old), "relaunch \(relaunch): the key Unpair was asked to remove read as paired")
            #expect(slot.read() == .paired(new), "relaunch \(relaunch)")
        }
    }

    // MARK: - #268: the record's two stored copies

    /// The slot over a fake item, file and preferences copy, each call
    /// logged in `order` as `keychain.`, `record.` and `copy.<call>`.
    static func watched(_ order: OrderLog, items: FakeTopicStore, file: FakeTopicStore, copy: FakeTopicStore) -> PairedKeyStore {
        items.setObserver { order.append("keychain." + $0) }
        file.setObserver { order.append("record." + $0) }
        copy.setObserver { order.append("copy." + $0) }
        return PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy))
    }

    /// The slot reads the file, then the preferences copy, then the item,
    /// and that one reading decides: a new key committed in full right
    /// after the copy's read (written, both copies removed) reads as
    /// itself, and the key the outstanding Unpair named never reads as
    /// paired — after a relaunch with the file alone, and with the copy
    /// alone.
    @Test func theSlotReadsBothCopiesBeforeTheItem() throws {
        let order = OrderLog()
        _ = Self.watched(order, items: FakeTopicStore(), file: FakeTopicStore(), copy: FakeTopicStore()).read()
        #expect(order.all == ["record.read", "copy.read", "keychain.read"], "\(order.all)")

        for fileOnly in [true, false] {
            let stored = FakeTopicStore()
            let disk = FakeTopicStore()
            let kept = FakeTopicStore()
            let old = try Self.phone()
            let first = PairedKeyStore(items: stored, unpairs: UnpairRecord(medium: disk, preference: kept))
            #expect(first.commit(old))
            stored.setFailDeletes(true)
            (fileOnly ? kept : disk).setFailWrites(true)
            #expect(!first.unpair())
            #expect((fileOnly ? disk : kept).storedValue != nil && (fileOnly ? kept : disk).storedValue == nil,
                    "file only \(fileOnly): vacuity: one stored copy")

            let step = InterleavingTopicStore.Step()
            let slot = PairedKeyStore(items: InterleavingTopicStore(stored, step: step),
                                      unpairs: UnpairRecord(medium: disk, preference: InterleavingTopicStore(kept, step: step)))
            #expect(slot.read() == .unpairOutstanding, "file only \(fileOnly): vacuity: the relaunch holds it")
            let new = try Self.phone(Self.otherKey)
            var committed = false
            step.arm { committed = slot.commit(new) }
            let reading = slot.read()
            #expect(step.ran && committed && stored.storedValue == PairedKeyStore.text(of: new), "file only \(fileOnly): vacuity")
            #expect(disk.storedValue == nil && kept.storedValue == nil, "file only \(fileOnly): vacuity: both copies removed")
            #expect(reading != .paired(old), "file only \(fileOnly): the key Unpair was asked to remove read as paired")
            #expect(slot.read() == .paired(new), "file only \(fileOnly)")
        }
    }

    /// Unpair writes the file, then the preferences copy, both before the
    /// keychain is asked to delete the key; a deletion that went through
    /// removes the file, then the copy.
    @Test func unpairWritesBothCopiesBeforeTheDeletionAndRemovesBothAfterIt() throws {
        let order = OrderLog()
        let items = FakeTopicStore()
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        let store = Self.watched(order, items: items, file: file, copy: copy)
        #expect(store.commit(try Self.phone()))
        items.setFailDeletes(true)
        let start = order.all.count
        #expect(!store.unpair())
        let refused: [String] = Array(order.all.dropFirst(start))
        #expect(refused == ["keychain.read", "record.write", "copy.write", "keychain.delete"], "\(refused)")
        #expect(file.storedValue != nil && file.storedValue == copy.storedValue, "the same record in both")
        #expect(store.read() == .unpairOutstanding)

        items.setFailDeletes(false)
        let again = order.all.count
        #expect(store.unpair())
        let removals: [String] = order.all.dropFirst(again).filter { $0.hasSuffix(".delete") }
        #expect(removals == ["keychain.delete", "record.delete", "copy.delete"], "\(removals)")
        #expect(file.storedValue == nil && copy.storedValue == nil && store.read() == .notPaired)
    }

    /// A refused Unpair whose file write, or whose preferences write, the
    /// Mac refused is still held after a relaunch, by the other copy; Try
    /// Again there removes the item and both copies.
    @Test func eitherCopyAloneHoldsARefusedUnpairAcrossARelaunch() throws {
        for fileRefused in [true, false] {
            let items = FakeTopicStore()
            let file = FakeTopicStore()
            let copy = FakeTopicStore()
            let first = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy))
            #expect(first.commit(try Self.phone()))
            items.setFailDeletes(true)
            (fileRefused ? file : copy).setFailWrites(true)
            #expect(!first.unpair())
            #expect((fileRefused ? file : copy).storedValue == nil, "file refused \(fileRefused): vacuity: one copy refused")

            let relaunch = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy))
            #expect(relaunch.read() == .unpairOutstanding, "file refused \(fileRefused)")
            items.setFailDeletes(false)
            #expect(relaunch.retryUnpair())
            #expect(items.storedValue == nil && file.storedValue == nil && copy.storedValue == nil, "file refused \(fileRefused)")
            #expect(relaunch.read() == .notPaired, "file refused \(fileRefused)")
        }
    }

    /// A key written after a refused Unpair removes the file, then the
    /// copy, and reads as the pairing; a refused key write ends nothing:
    /// both copies stand.
    @Test func aNewKeyWrittenRemovesBothCopies() throws {
        let order = OrderLog()
        let items = FakeTopicStore()
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        let store = Self.watched(order, items: items, file: file, copy: copy)
        #expect(store.commit(try Self.phone()))
        items.setFailDeletes(true)
        #expect(!store.unpair())
        items.setFailWrites(true)
        let second = try Self.phone(Self.otherKey)
        #expect(!store.commit(second))
        #expect(file.storedValue != nil && copy.storedValue != nil && store.read() == .unpairOutstanding, "both copies stand")

        items.setFailWrites(false)
        let start = order.all.count
        #expect(store.commit(second))
        let committed: [String] = Array(order.all.dropFirst(start))
        #expect(committed == ["keychain.write", "record.delete", "copy.delete"], "\(committed)")
        #expect(file.storedValue == nil && copy.storedValue == nil && store.read() == .paired(second))
    }

    /// After a relaunch, the preferences copy alone names one key and the
    /// slot holds another: that other reads as the pairing, and Try Again
    /// deletes nothing and removes the copy, which holds nothing stored.
    @Test func tryAgainAfterARelaunchIsBoundToTheItemTheCopyNames() throws {
        let named = try Self.phone()
        let stored = try Self.phone(Self.otherKey)
        let items = FakeTopicStore(PairedKeyStore.text(of: stored))
        let copy = FakeTopicStore(UnpairRecord.text(of: UnpairRecord.Named(item: UnpairRecord.digest(of: .found(PairedKeyStore.text(of: named))))))
        let relaunch = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore(), preference: copy))
        #expect(relaunch.read() == .paired(stored), "the copy names another key")
        #expect(relaunch.retryUnpair())
        #expect(items.deleteCount == 0 && items.storedValue == PairedKeyStore.text(of: stored), "Try Again deletes nothing")
        #expect(copy.storedValue == nil && copy.deleteCount == 1, "the copy goes")
        #expect(relaunch.read() == .paired(stored))
    }

    // MARK: - The real store's item (recording fake keychain)

    /// One generic-password item addressed by its own account, labelled for
    /// Keychain Access, never synchronizable; the topic's item untouched.
    @Test func thePairedKeyIsItsOwnNonSynchronizableItem() throws {
        #expect(KeychainItemName.pairedPhone == KeychainItemName(service: "com.muratalkan.napcat", account: "paired-iphone-key"))
        #expect(KeychainItemName.pairedPhone != KeychainItemName.ntfyTopic)
        let fake = RecordingKeychainCalls()
        let items = KeychainTopicStore(item: .pairedPhone, calls: fake.api)
        let add = items.addAttributes(Data("x".utf8))
        #expect(add[kSecAttrAccount as String] as? String == "paired-iphone-key")
        #expect(add[kSecAttrLabel as String] as? String == "NapCat paired iPhone key")
        #expect(add[kSecAttrSynchronizable as String] == nil && add[kSecUseDataProtectionKeychain as String] == nil)
        #expect(KeychainTopicStore(item: .ntfyTopic, calls: fake.api).addAttributes(Data())[kSecAttrLabel as String] as? String
                == KeychainTopicStore.itemLabel, "the topic's label is unchanged")

        // A pairing is one add, then an update in place: one item, swapped whole.
        let store = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()))
        #expect(store.commit(try Self.phone()))
        #expect(store.commit(try Self.phone(Self.otherKey)))
        #expect(fake.calls.map(\.name) == ["update", "add", "update"])
        #expect(store.read() == .paired(try Self.phone(Self.otherKey)))
        #expect(store.unpair() && fake.storedData == nil)
    }
}
