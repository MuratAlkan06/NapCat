// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// #339: THE one way a test seeds a live marker without a commit through the
/// slot: the marker's exact text, naming the item `items` holds now, put
/// into `medium` as its stored value (no call of the app's is made). With no
/// item stored, the medium holds nothing.
enum LiveMarkerSeed {
    static func seed(_ medium: FakeTopicStore, naming items: FakeTopicStore) {
        medium.replaceValue(items.storedValue.flatMap { UnpairRecord.digest(of: .found($0)) }.map(PairingLiveMarker.text(naming:)))
    }
}

/// #339: the pairing's live marker alone — its text, read strictly; its
/// reading, which names nothing while it was removed this run; its write,
/// which counts only once it reads back; its removal, owed until a read
/// finds no marker — over fakes and over a real file in the test's own
/// scratch folder (never the approvals folder).
struct PairingLiveMarkerTests {
    static let item: [UInt8] = Array(SHA256.hash(data: Data("napcat-paired-v1\nkey:00\n".utf8)))
    static let otherItem: [UInt8] = Array(SHA256.hash(data: Data("napcat-paired-v1\nkey:11\n".utf8)))
    static let held: TopicStoreRead = .found("napcat-paired-v1\nkey:00\n")

    // MARK: - The text

    @Test func theMarkerIsTwoFixedLines() {
        let text = PairingLiveMarker.text(naming: Self.item)
        #expect(text == "napcat-pairing-live-v1\nitem:" + ApprovalSigning.lowercaseHex(Self.item) + "\n")
        #expect(PairingLiveMarker.item(from: text) == Self.item)
        #expect(UnpairRecordFile.liveMarkerName == "napcat-pairing-live")
    }

    /// Anything but exactly that form names nothing: there is no value that
    /// names every item.
    @Test func anythingButThatFormNamesNothing() {
        let good = PairingLiveMarker.text(naming: Self.item)
        let hex = ApprovalSigning.lowercaseHex(Self.item)
        let forms: [(String, String)] = [
            ("junk", "junk"),
            ("empty", ""),
            ("an extra line", good + "note:x\n"),
            ("no final line feed", String(good.dropLast())),
            ("CRLF", good.replacingOccurrences(of: "\n", with: "\r\n")),
            ("another header", good.replacingOccurrences(of: "napcat-pairing-live-v1", with: "napcat-pairing-live-v2")),
            ("the record's header", good.replacingOccurrences(of: "napcat-pairing-live-v1", with: "napcat-unpair-v1")),
            ("uppercase hex", good.replacingOccurrences(of: hex, with: hex.uppercased())),
            ("63 digits", good.replacingOccurrences(of: hex, with: String(hex.dropLast()))),
            ("65 digits", good.replacingOccurrences(of: hex, with: hex + "0")),
            ("62 digits", good.replacingOccurrences(of: hex, with: String(hex.dropLast(2)))),
            ("66 digits", good.replacingOccurrences(of: hex, with: hex + "00")),
            ("item:unknown", "napcat-pairing-live-v1\nitem:unknown\n"),
            ("no digits", "napcat-pairing-live-v1\nitem:\n"),
            ("a space before the digits", good.replacingOccurrences(of: "item:", with: "item: ")),
            ("another label", good.replacingOccurrences(of: "item:", with: "key:")),
        ]
        for (name, text) in forms {
            #expect(text != good, "\(name) did not apply")
            #expect(PairingLiveMarker.item(from: text) == nil, "\(name) named an item")
            let medium = FakeTopicStore(text)
            #expect(PairingLiveMarker(medium: medium).reading() == nil, "\(name): the reading names nothing")
        }
    }

    /// "Names" is true only when a marker and an item are both there and
    /// equal: no marker never names no item.
    @Test func namesNeedsBothSidesAndEquality() {
        #expect(PairingLiveMarker.names(UnpairRecord.digest(of: Self.held), Self.held))
        #expect(!PairingLiveMarker.names(Self.otherItem, Self.held), "another item")
        #expect(!PairingLiveMarker.names(nil, Self.held), "no marker")
        #expect(!PairingLiveMarker.names(nil, .notFound), "nothing on either side")
        #expect(!PairingLiveMarker.names(nil, .failed(status: -25308)), "no marker, a refused read")
        #expect(!PairingLiveMarker.names(Self.item, .notFound), "no item")
        #expect(!PairingLiveMarker.names(Self.item, .failed(status: -25308)), "a refused item read")
    }

    // MARK: - The marker over a fake

    /// Mark, read, remove: the write counts once it reads back; the removal
    /// counts once a read finds no marker, and from before it is asked for
    /// the marker names nothing.
    @Test func aMarkerIsMarkedReadAndRemoved() {
        let medium = FakeTopicStore()
        let marker = PairingLiveMarker(medium: medium)
        #expect(marker.reading() == nil && !marker.removalOwed)
        let reads = medium.readCount
        #expect(marker.mark(naming: Self.held))
        #expect(medium.storedValue == PairingLiveMarker.text(naming: Self.item) && medium.readCount == reads + 1, "written, then read back")
        #expect(marker.reading() == Self.item)
        marker.remove()
        #expect(medium.storedValue == nil && !marker.removalOwed && marker.reading() == nil)
        #expect(!marker.mark(naming: .notFound) && !marker.mark(naming: .failed(status: -25308)), "no item text, no marker")
        #expect(medium.writeCount == 1, "nothing written for them")
    }

    /// A removal the Mac refuses, or takes while the marker still reads, is
    /// owed; the marker names nothing meanwhile, and `removeOwed` lands it
    /// once the Mac allows. With nothing owed, nothing is called; a new
    /// marker over the same medium owes nothing.
    @Test func aRemovalTheMacRefusesIsOwedAndTriedAgain() {
        for accepted in [false, true] {
            let medium = FakeTopicStore()
            let marker = PairingLiveMarker(medium: medium)
            #expect(marker.mark(naming: Self.held))
            let text = PairingLiveMarker.text(naming: Self.item)
            if accepted { medium.setReadAnswer(.found(text)) } else { medium.setFailDeletes(true) }
            marker.remove()
            #expect(marker.removalOwed, "accepted \(accepted): owed")
            let reads = medium.readCount
            #expect(marker.reading() == nil && medium.readCount == reads, "accepted \(accepted): names nothing, reads no file")
            marker.removeOwed()
            #expect(marker.removalOwed, "accepted \(accepted): still refused")
            medium.setFailDeletes(false)
            medium.setReadAnswer(nil)
            medium.replaceValue(text)
            marker.removeOwed()
            #expect(!marker.removalOwed && medium.storedValue == nil, "accepted \(accepted): landed")
            let calls = (medium.readCount, medium.writeCount, medium.deleteCount)
            marker.removeOwed()
            #expect((medium.readCount, medium.writeCount, medium.deleteCount) == calls, "accepted \(accepted): nothing owed, no call")
            #expect(marker.reading() == nil, "accepted \(accepted): still removed this run")
        }
        let medium = FakeTopicStore()
        medium.setFailDeletes(true)
        let first = PairingLiveMarker(medium: medium)
        #expect(first.mark(naming: Self.held))
        first.remove()
        #expect(first.removalOwed)
        medium.replaceValue(nil)
        let relaunched = PairingLiveMarker(medium: medium)
        #expect(!relaunched.removalOwed && relaunched.reading() == nil, "a relaunch owes nothing")
        relaunched.removeOwed()
        #expect(medium.deleteCount == 1, "and removes nothing on its own")
    }

    /// The write counts only on the Mac's yes and the text reading back; a
    /// counted write ends "removed this run" and any removal owed; one that
    /// does not count leaves both.
    @Test func aWriteCountsOnlyOnceItReadsBack() {
        let medium = FakeTopicStore()
        let marker = PairingLiveMarker(medium: medium)
        medium.setFailDeletes(true)
        marker.remove()
        #expect(marker.removalOwed)
        medium.setFailWrites(true)
        #expect(!marker.mark(naming: Self.held), "refused")
        medium.setFailWrites(false)
        medium.setReadAnswer(.found("something else"))
        #expect(!marker.mark(naming: Self.held), "taken, but another text reads back")
        medium.setReadAnswer(nil)
        #expect(marker.removalOwed && marker.reading() == nil, "neither counted: still removed and owed")
        #expect(marker.mark(naming: Self.held))
        #expect(!marker.removalOwed && marker.reading() == Self.item, "a counted write ends both")
    }

    /// From before the removal is asked for, the marker names nothing: a
    /// reading taken while the Mac is still answering the removal finds it
    /// removed, and waits on nothing.
    @Test func aReadingDuringTheRemovalFindsItRemoved() {
        let medium = FakeTopicStore()
        let marker = PairingLiveMarker(medium: medium)
        #expect(marker.mark(naming: Self.held))
        let seen = OrderLog()
        medium.setObserver { call in
            guard call == "delete" else { return }
            seen.append(marker.reading() == nil ? "nothing" : "named")
        }
        marker.remove()
        medium.setObserver(nil)
        #expect(seen.all == ["nothing"])
    }

    /// Building a marker, a slot or a pairing world calls no store: nothing
    /// is read or written at launch.
    @Test @MainActor func buildingAMarkerASlotOrAWorldCallsNoStore() {
        let medium = FakeTopicStore()
        let items = FakeTopicStore()
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        let marker = PairingLiveMarker(medium: medium)
        _ = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy), liveMarker: marker)
        for store in [medium, items, file, copy] {
            #expect(store.readCount == 0 && store.writeCount == 0 && store.deleteCount == 0)
        }
        let world = PairingWorld()
        for store in [world.markerMedium, world.items, world.unpairMedium, world.unpairCopy] {
            #expect(store.readCount == 0 && store.writeCount == 0 && store.deleteCount == 0)
        }
    }

    // MARK: - The floor keeps a prompt that names the marker's file

    /// A prompt that names the marker's file, bare, or holds its first line
    /// is kept on the Mac: the floor's own names cover both (and
    /// ApprovalFloorTests' parity row pins the two to that name).
    @Test func aPromptNamingTheMarkersFileIsKept() {
        for command in ["cat " + UnpairRecordFile.liveMarkerName, "rm " + UnpairRecordFile.liveMarkerName,
                        "ls -l approvals/" + UnpairRecordFile.liveMarkerName] {
            #expect(ApprovalFloorTests.groups([.naming(command)]) == [.ownNames], "\(command)")
        }
        #expect(ApprovalFloorTests.groups([.freeText(PairingLiveMarker.header + "\n")]) == [.ownNames])
    }

    // MARK: - The marker over a real file (a scratch folder)

    /// The marker's file in a scratch folder: `<scratch>/approvals/` and the
    /// marker's own name, the folder not yet made.
    static func withMarkerFile(_ body: (_ folder: String, _ file: UnpairRecordFile) throws -> Void) throws {
        try UnpairRecordTests.withScratch { folder, _ in
            try body(folder, UnpairRecordFile(path: folder + "/" + UnpairRecordFile.liveMarkerName))
        }
    }

    /// A write makes the folder 0700 and the file 0600 and reads back; a
    /// removal of a missing file counts.
    @Test func overARealFileTheMarkerIsWrittenReadAndRemoved() throws {
        try Self.withMarkerFile { folder, file in
            let marker = PairingLiveMarker(medium: file)
            marker.remove()
            #expect(!marker.removalOwed, "removing a missing file counts")
            #expect(marker.mark(naming: Self.held) && marker.reading() == Self.item)
            var info = stat()
            #expect(lstat(folder, &info) == 0 && info.st_mode & 0o777 == 0o700, "the folder is made, 0700")
            #expect(lstat(file.path!, &info) == 0 && info.st_mode & 0o777 == 0o600, "the marker is 0600")
            marker.remove()
            #expect(!marker.removalOwed && file.read() == .notFound)
        }
    }

    /// Anything at the path but a small regular text file names nothing: a
    /// symlink to a good marker, a FIFO (read without waiting), a folder, a
    /// file longer than a marker may be.
    @Test func overARealFileAnythingButASmallRegularFileNamesNothing() throws {
        let good = PairingLiveMarker.text(naming: Self.item)
        let plants: [(String, (String, String) throws -> Void)] = [
            ("a symlink", { folder, path in
                try good.write(toFile: folder + "/target", atomically: true, encoding: .utf8)
                try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: folder + "/target")
            }),
            ("a FIFO", { _, path in #expect(mkfifo(path, 0o600) == 0) }),
            ("a folder", { _, path in try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false) }),
            ("too large", { _, path in
                try (good + String(repeating: "x", count: UnpairRecordFile.maxBytes)).write(toFile: path, atomically: true, encoding: .utf8)
            }),
        ]
        for (name, plant) in plants {
            try Self.withMarkerFile { folder, file in
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
                try plant(folder, file.path!)
                #expect(PairingLiveMarker(medium: file).reading() == nil, "\(name)")
            }
        }
        try Self.withMarkerFile { folder, file in
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            try good.write(toFile: file.path!, atomically: true, encoding: .utf8)
            #expect(PairingLiveMarker(medium: file).reading() == Self.item, "vacuity: the good marker names its item")
        }
    }
}
