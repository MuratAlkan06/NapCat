// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// `ScratchDefaults` (#286): defaults of a test's own, kept in this process.
struct ScratchDefaultsTests {
    static let key = "scratchValue"

    private func own(_ defaults: UserDefaults, _ scratch: ScratchDefaults) -> String? {
        defaults.persistentDomain(forName: scratch.suite)?[Self.key] as? String
    }

    /// A count that many threads add to.
    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var counted = 0

        var value: Int { lock.withLock { counted } }
        func add() { lock.withLock { counted += 1 } }
    }

    /// A value set is the domain's own, and a second instance reads it as a
    /// relaunch would.
    @Test func aValueIsTheDomainsOwnAndASecondInstanceReadsIt() {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        #expect(own(scratch, scratch) == nil, "nothing set yet")
        scratch.set("mine", forKey: Self.key)
        let relaunched = ScratchDefaults(over: scratch)
        #expect(own(relaunched, scratch) == "mine")
        #expect(relaunched.string(forKey: Self.key) == "mine")
        relaunched.set("changed", forKey: Self.key)
        #expect(own(scratch, scratch) == "changed", "and what it writes is read back")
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
        #expect(ScratchDefaults(over: scratch).string(forKey: Self.key) == nil, "a search list is its instance's own")

        scratch.set("mine", forKey: Self.key)
        #expect(scratch.string(forKey: Self.key) == "mine", "its own comes first")
        scratch.removeObject(forKey: Self.key)
        #expect(own(scratch, scratch) == nil)
        #expect(own(other, other) == "theirs", "a removal reaches its own domain alone")
        scratch.removeSuite(named: other.suite)
        #expect(scratch.string(forKey: Self.key) == nil, "searched no more")
    }

    /// What is registered is read last, and is nobody's own.
    @Test func aRegisteredValueIsReadLastAndIsNoOnesOwn() {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        scratch.register(defaults: [Self.key: "registered"])
        #expect(scratch.string(forKey: Self.key) == "registered")
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "registered")
        #expect(own(scratch, scratch) == nil, "not its own")
        scratch.set("mine", forKey: Self.key)
        #expect(scratch.string(forKey: Self.key) == "mine")
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "mine")
    }

    /// Each getter reads what the preferences would give: a number as text
    /// and text as a number, a switch as 0 or 1, and nothing for a value of
    /// another kind.
    @Test func aGetterReadsAValueAsThePreferencesDo() {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        scratch.set(true, forKey: "switch")
        scratch.set(7, forKey: "number")
        scratch.set(1.5, forKey: "fraction")
        scratch.set("12", forKey: "text")
        scratch.set(["a", "b"], forKey: "list")
        #expect(scratch.bool(forKey: "switch"))
        #expect(scratch.object(forKey: "switch") as? Bool == true)
        #expect(scratch.integer(forKey: "switch") == 1)
        #expect(scratch.string(forKey: "number") == "7")
        #expect(scratch.double(forKey: "number") == 7)
        #expect(scratch.object(forKey: "fraction") as? Double == 1.5)
        #expect(scratch.integer(forKey: "text") == 12)
        #expect(scratch.stringArray(forKey: "list") == ["a", "b"])
        #expect(scratch.string(forKey: "list") == nil, "a list is no text")
        #expect(!scratch.bool(forKey: "absent"))
        scratch.set(nil, forKey: "number")
        #expect(scratch.object(forKey: "number") == nil, "nil removes")
        scratch.set(URL(fileURLWithPath: "/Users/someone/file.txt"), forKey: "file")
        #expect(scratch.string(forKey: "file") == "/Users/someone/file.txt", "a file is kept as its path")
        #expect(scratch.url(forKey: "file")?.path == "/Users/someone/file.txt")
        scratch.set(URL(string: "https://example.com/page"), forKey: "page")
        #expect(scratch.url(forKey: "page")?.absoluteString == "https://example.com/page")
        #expect(scratch.url(forKey: "list") == nil, "a list is no address")
    }

    /// Every read gives the last value written, on the writing instance and
    /// on another, with many domains written and discarded at once.
    @Test func everyReadGivesTheLastValueWritten() {
        let wrong = Count()
        DispatchQueue.concurrentPerform(iterations: 200) { _ in
            let scratch = ScratchDefaults()
            let second = ScratchDefaults(over: scratch)
            for round in 0 ..< 50 {
                let on: Bool = round % 2 == 0
                scratch.set(on, forKey: Self.key)
                let own: Bool? = scratch.persistentDomain(forName: scratch.suite)?[Self.key] as? Bool
                if scratch.bool(forKey: Self.key) != on || second.bool(forKey: Self.key) != on || own != on {
                    wrong.add()
                }
            }
            scratch.discard()
        }
        #expect(wrong.value == 0)
    }

    /// Discarded, the domain is empty; and nothing it was given, before or
    /// after, ever was in a file.
    @Test func nothingIsLeftOnceItIsDiscarded() {
        let scratch = ScratchDefaults()
        let folder: String = (scratch.suite as NSString).deletingLastPathComponent
        #expect(folder.hasPrefix(FileManager.default.temporaryDirectory.path), "a temporary folder")
        scratch.set("mine", forKey: Self.key)
        #expect(scratch.synchronize())
        #expect(!FileManager.default.fileExists(atPath: folder))
        scratch.discard()
        #expect(own(scratch, scratch) == nil, "the domain is empty")
        #expect(scratch.object(forKey: Self.key) == nil)
        scratch.set("late", forKey: Self.key)
        #expect(own(scratch, scratch) == nil, "and stays forgotten")
        #expect(!FileManager.default.fileExists(atPath: folder))
    }

    /// The calls that read or write a value. None is left to
    /// `UserDefaults`, which would ask the preferences daemon.
    static let calls: [String] = [
        "objectForKey:", "setObject:forKey:", "removeObjectForKey:", "stringForKey:", "arrayForKey:",
        "dictionaryForKey:", "dataForKey:", "stringArrayForKey:", "integerForKey:", "floatForKey:", "doubleForKey:",
        "boolForKey:", "URLForKey:", "setInteger:forKey:", "setFloat:forKey:", "setDouble:forKey:", "setBool:forKey:",
        "setURL:forKey:", "registerDefaults:", "addSuiteNamed:", "removeSuiteNamed:", "dictionaryRepresentation",
        "persistentDomainForName:", "setPersistentDomain:forName:", "removePersistentDomainForName:",
    ]

    @Test(arguments: calls) func noCallIsLeftToThePreferences(_ name: String) {
        let selector = NSSelectorFromString(name)
        #expect(class_getInstanceMethod(UserDefaults.self, selector) != nil, "vacuity: it is one of its calls")
        #expect(class_getMethodImplementation(ScratchDefaults.self, selector)
                != class_getMethodImplementation(UserDefaults.self, selector))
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

    /// The helper hands nothing on to the real suite it opens: opening it is
    /// its only use of `super`.
    @Test func theHelperOnlyOpensItsRealSuite() throws {
        let text: String = try #require(try Self.testSources()[Self.helper])
        let opened: Int = text.components(separatedBy: "super.init(suite" + "Name: suite)!").count - 1
        #expect(opened == 2)
        #expect(text.components(separatedBy: "super.").count - 1 == opened)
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
