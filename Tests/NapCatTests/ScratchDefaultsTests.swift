// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// `ScratchDefaults` (#286): a real domain of a test's own, whose file goes
/// with it.
struct ScratchDefaultsTests {
    static let key = "scratchValue"

    private func own(_ defaults: UserDefaults, _ scratch: ScratchDefaults) -> String? {
        defaults.persistentDomain(forName: scratch.suite)?[Self.key] as? String
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// A value set is the domain's own, a second instance reads it as a
    /// relaunch would, and it is kept in the one file of the test's folder.
    @Test func aValueIsTheDomainsOwnAndASecondInstanceReadsIt() throws {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        #expect(own(scratch, scratch) == nil, "nothing set yet")
        scratch.set("mine", forKey: Self.key)
        let relaunched = UserDefaults(over: scratch)
        #expect(own(relaunched, scratch) == "mine")
        #expect(relaunched.string(forKey: Self.key) == "mine")
        relaunched.set("changed", forKey: Self.key)
        #expect(own(scratch, scratch) == "changed", "and what it writes is read back")

        #expect(scratch.synchronize())
        let files: [String] = try FileManager.default.contentsOfDirectory(atPath: scratch.folder.path)
        #expect(files == ["suite.plist"], "its file lies in its own folder")
    }

    /// Two are apart, and one that searches the other sees its value
    /// through the search list only, never as its own.
    @Test func aValueOfAnotherDomainIsNeverItsOwn() {
        let scratch = ScratchDefaults()
        let other = ScratchDefaults()
        defer {
            scratch.discard()
            other.discard()
        }
        other.set("theirs", forKey: Self.key)
        #expect(scratch.string(forKey: Self.key) == nil, "two are apart")
        scratch.addSuite(named: other.suite)
        #expect(scratch.string(forKey: Self.key) == "theirs", "vacuity: the search list holds it")
        #expect(own(scratch, scratch) == nil, "not its own")

        scratch.set("mine", forKey: Self.key)
        #expect(scratch.string(forKey: Self.key) == "mine", "its own comes first")
        scratch.removeObject(forKey: Self.key)
        #expect(own(scratch, scratch) == nil)
        #expect(own(other, other) == "theirs", "a removal reaches its own domain alone")
    }

    /// Discarded, its folder and file are gone. A write that comes later
    /// makes the folder again, inside the run's folder, which goes when the
    /// test process ends (`theRunsFolderGoesWithTheProcess`).
    @Test func nothingIsLeftOnceItIsDiscarded() {
        let scratch = ScratchDefaults()
        scratch.set("mine", forKey: Self.key)
        #expect(exists(scratch.folder), "vacuity: it was there")
        scratch.discard()
        #expect(!exists(scratch.folder))
        #expect(own(scratch, scratch) == nil, "and the domain is empty")

        scratch.set("late", forKey: Self.key)
        #expect(scratch.folder.deletingLastPathComponent().path == ScratchDefaults.runFolder.path)
        scratch.discard()
        #expect(!exists(scratch.folder))
    }
}

/// The lock that keeps it so: a test file opens a defaults domain through
/// `ScratchDefaults` only. A domain opened by name leaves its file in
/// ~/Library/Preferences.
struct ScratchDefaultsStructureTests {
    typealias Sources = [String: String]

    static let directory = "Tests/NapCatTests/"
    static let helper = directory + "ScratchDefaults.swift"

    /// The files that still open one by name, to follow. A file that has
    /// moved leaves this list; none joins it.
    static let stillToMove: Set<String> = [
        directory + "CloudKitRecordResultTests.swift",
        directory + "PersistenceTests.swift",
        directory + "PhoneTransportStructureTests.swift",
        directory + "SettingsWindowTests.swift",
    ]

    /// Opens none: its canaries quote the call as text.
    static let quotesTheCall: Set<String> = [directory + "RemoteApprovalsStructureTests.swift"]

    /// The files that open theirs through the helper.
    static let moved: [String] = [
        "ChargeLimiterTests", "CompositeMessageSenderTests", "FinishAlertControllerTests", "LidGuardControllerTests",
        "LidGuardStructureTests", "LidLockControllerTests", "LidLockStructureTests", "MenuPanelPresentationTests",
        "MenuStateModelTests", "PairingPresentationTests", "PhoneTransportPanelTests", "RemoteStopToggleTests",
        "ScaffoldTests", "ScreenLockControllerTests", "UnpairRecordTests", "UpdateCheckControllerTests",
    ].map { directory + $0 + ".swift" }

    /// Opening a domain by name, or writing one by name without opening it
    /// (spelled split, so this file does not match itself).
    static let byName: [String] = [
        "\\bsuite" + "Name\\s*:",
        "\\bsetPersistent" + "Domain\\s*\\(",
        "\\bCFPreferences" + "Set\\w*\\s*\\(",
    ]

    /// Every test file by its path, as written (comments too: no test file
    /// has a reason to spell the call).
    static func testSources() throws -> Sources {
        let folder = LidGuardStructureTests.repoRoot().appendingPathComponent(directory)
        var sources: Sources = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".swift") {
            sources[directory + name] = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        }
        return sources
    }

    static func opensByName(_ text: String) -> Bool {
        byName.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// The files that open one by name and are not on a list.
    static func openers(_ sources: Sources) -> [String] {
        let exempt: Set<String> = stillToMove.union(quotesTheCall).union([helper])
        return sources.filter { !exempt.contains($0.key) && opensByName($0.value) }.keys.sorted()
    }

    /// The files on the list of those to follow that open none any more.
    static func staleEntries(_ sources: Sources) -> [String] {
        stillToMove.filter { !opensByName(sources[$0] ?? "") }.sorted()
    }

    @Test func aTestFileOpensItsDefaultsThroughTheHelper() throws {
        let sources = try Self.testSources()
        #expect(sources.count > 100, "vacuity: the scan sees the whole suite")
        #expect(Self.opensByName(sources[Self.helper] ?? ""), "vacuity: the helper opens one by name")
        for path in Self.moved {
            #expect(sources[path]?.contains("ScratchDefaults()") == true, "vacuity: \(path)")
        }
        let openers: [String] = Self.openers(sources)
        #expect(openers.isEmpty, "open a defaults domain by name, use ScratchDefaults: \(openers)")
        let stale: [String] = Self.staleEntries(sources)
        #expect(stale.isEmpty, "open none by name any more, take them off the list: \(stale)")
    }

    /// The run's folder, with all that is left in it, is removed as the test
    /// process ends: registered once, where its name is made.
    @Test func theRunsFolderGoesWithTheProcess() throws {
        let text: String = try #require(try Self.testSources()[Self.helper])
        let made: String = """
            static let runFolder: URL = {
                atexit { try? FileManager.default.removeItem(at: ScratchDefaults.runFolder) }
                return FileManager.default.temporaryDirectory.
        """
        #expect(text.contains(made))
        let name: String = ScratchDefaults.runFolder.path
        #expect(name.hasPrefix(FileManager.default.temporaryDirectory.path), "a temporary folder")
    }

    /// Canary: each way of opening one by name, added to each moved file
    /// and to a new one, is caught, and so is a stale entry of the list.
    @Test func theLockCatchesADomainOpenedByName() throws {
        let sources = try Self.testSources()
        let label = "suite" + "Name"
        let plants: [String] = [
            "let zz = UserDefaults(\(label): \"com.example.tests.\\(UUID().uuidString)\")!",
            "let zz = UserDefaults.init(\(label) : name)",
            "let zz = RemovalRecordingDefaults(\(label): name)!",
            "defaults.setPersistent" + "Domain([:], forName: name)",
            "CFPreferences" + "SetAppValue(key, value, name)",
        ]
        for path in Self.moved + [Self.directory + "ZZNewTests.swift"] {
            let text: String = sources[path] ?? ""
            let clean: Sources = [path: text]
            try #require(Self.openers(clean).isEmpty, "canary baseline must be clean")
            for plant in plants {
                let changed: Sources = [path: text + "\n" + plant]
                #expect(Self.openers(changed).first == path, "canary '\(plant)' in \(path) must be caught")
            }
        }
        var allMoved = sources
        for path in Self.stillToMove { allMoved[path] = "let defaults = ScratchDefaults()" }
        #expect(Self.staleEntries(allMoved) == Self.stillToMove.sorted(), "a stale entry must be caught")
    }
}
