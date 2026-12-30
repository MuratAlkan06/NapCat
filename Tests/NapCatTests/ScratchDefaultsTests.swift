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
        scratch.register(defaults: [Self.key: "registered before"])
        scratch.register(defaults: [Self.key: "registered"])
        #expect(scratch.string(forKey: Self.key) == "registered", "the last one registered")
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "registered")
        #expect(own(scratch, scratch) == nil, "not its own")
        let (other, later) = (ScratchDefaults(), ScratchDefaults())
        defer { [other, later].forEach { $0.discard() } }
        other.set("theirs", forKey: Self.key)
        later.set("later", forKey: Self.key)
        for searched in [other, later] { scratch.addSuite(named: searched.suite) }
        #expect(scratch.string(forKey: Self.key) == "theirs", "the search list comes before it, in the order added")
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "theirs")
        scratch.set("mine", forKey: Self.key)
        #expect(scratch.string(forKey: Self.key) == "mine")
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "mine")
        scratch.removeObject(forKey: Self.key)
        #expect(ScratchDefaults(over: scratch).object(forKey: Self.key) == nil, "what is registered is its instance's own")
    }

    /// A launch argument is read first and is nobody's own; and no other
    /// instance reads it, nor does the process.
    @Test func aLaunchArgumentIsReadFirstAndIsItsInstancesOwn() {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        let (arguments, registered) = (UserDefaults.argumentDomain, UserDefaults.registrationDomain)
        scratch.set("mine", forKey: Self.key)
        scratch.setVolatileDomain([Self.key: "argument", "number": 7], forName: arguments)
        #expect(scratch.string(forKey: Self.key) == "argument")
        #expect(scratch.integer(forKey: "number") == 7)
        #expect(scratch.dictionaryRepresentation()[Self.key] as? String == "argument")
        #expect(own(scratch, scratch) == "mine", "not its own")
        #expect(scratch.volatileDomain(forName: arguments).keys.sorted() == ["number", Self.key])
        #expect(ScratchDefaults(over: scratch).string(forKey: Self.key) == "mine", "nor another instance's")
        #expect(UserDefaults().volatileDomain(forName: arguments)[Self.key] == nil, "nor the process's")

        scratch.setVolatileDomain([:], forName: arguments)
        #expect(scratch.string(forKey: Self.key) == "mine", "set anew, the arguments before are gone")
        #expect(scratch.object(forKey: "number") == nil)
        scratch.register(defaults: ["number": 8])
        #expect(scratch.volatileDomain(forName: registered)["number"] as? Int == 8, "what is registered is there by name")
        scratch.setVolatileDomain(["number": 9], forName: registered)
        #expect(scratch.integer(forKey: "number") == 9)
        #expect(UserDefaults().volatileDomain(forName: registered)["number"] == nil, "nor is it the process's")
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
        #expect(scratch.integer(forKey: "fraction") == 1, "not rounded")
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

    /// Text, and what a real domain answers for it as a switch and as a
    /// whole number.
    static let texts: [(text: String, on: Bool, whole: Int)] = [
        ("", false, 0), ("0", false, 0), ("1", true, 1), ("2", false, 2), ("12", false, 12), ("-5", false, -5),
        ("+12", false, 12), ("01", false, 1), ("- 5", false, -5), ("--5", false, 0), (" 1", false, 1), ("1 ", false, 0),
        (" 42 ", false, 0), ("\n42", false, 42), ("42\n", false, 0), ("1.0", false, 0), ("12.7", false, 0),
        ("1e3", false, 0), ("12abc", false, 0), ("abc12", false, 0), ("\u{661}\u{662}", false, 0),
        ("9\u{301}5", false, 0),
        ("2147483647", false, 2_147_483_647), ("2147483648", false, 2_147_483_647),
        ("-99999999999999999999", false, -2_147_483_648),
        ("yes", true, 0), ("YES", true, 0), ("true", true, 0), ("True", true, 0), ("no", false, 0), ("false", false, 0),
        ("y", false, 0), ("T", false, 0), (" yes", false, 0), ("true ", false, 0), ("on", false, 0),
    ]

    @Test func textReadsAsASwitchANumberOrAPathAsThePreferencesReadIt() {
        let scratch = ScratchDefaults()
        defer { scratch.discard() }
        for (text, on, whole) in Self.texts {
            scratch.set(text, forKey: Self.key)
            #expect(scratch.bool(forKey: Self.key) == on, "\(text.debugDescription) as a switch")
            #expect(scratch.integer(forKey: Self.key) == whole, "\(text.debugDescription) as a whole number")
        }
        let numbers: [String: Double] = ["12.7": 12.7, " 42 ": 42, "1e3": 1000, "12abc": 12, "yes": 0]
        for (text, number) in numbers {
            scratch.set(text, forKey: Self.key)
            #expect(scratch.double(forKey: Self.key) == number, "\(text.debugDescription) as a number")
            #expect(scratch.float(forKey: Self.key) == Float(number), "\(text.debugDescription) as a number")
        }
        scratch.set("", forKey: Self.key)
        #expect(scratch.url(forKey: Self.key) == nil, "empty text is no path")
        scratch.set("/tmp/x\0y", forKey: Self.key)
        #expect(scratch.url(forKey: Self.key) == nil, "nor is text with a NUL")
        let address = "https://example.com/page"
        scratch.set(address, forKey: Self.key)
        let path: URL = NSURL(fileURLWithPath: address) as URL
        #expect(scratch.url(forKey: Self.key)?.absoluteString == path.absoluteString, "an address kept as text is a path")
    }

    /// Keeps nothing its setter for any value is given.
    private final class KeepingNothing: ScratchDefaults {
        override func set(_ value: Any?, forKey defaultName: String) {}
    }

    /// Every setter goes through the one for any value, as the preferences'
    /// do: defaults that override that one see each write.
    @Test func everySetterGoesThroughTheOneForAnyValue() {
        let keeping = ScratchDefaults()
        let keepingNothing = KeepingNothing()
        defer {
            keeping.discard()
            keepingNothing.discard()
        }
        for defaults in [keeping, keepingNothing] {
            defaults.set(true, forKey: "switch")
            defaults.set(1, forKey: "number")
            defaults.set(1.5, forKey: "fraction")
            defaults.set(Float(1.5), forKey: "short fraction")
            defaults.set(URL(fileURLWithPath: "/Users/someone/file.txt"), forKey: "file")
            defaults.set(URL(string: "https://example.com/page"), forKey: "page")
        }
        #expect(keeping.dictionaryRepresentation().count == 6, "vacuity: each is kept")
        #expect(keepingNothing.dictionaryRepresentation().keys.sorted() == [], "none goes around it")
    }

    #if compiler(>=6.2)
    /// The preferences hold property lists and stop at any other value; so
    /// does this.
    @Test func aValueThatIsNoPropertyListStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            ScratchDefaults().set(NSObject(), forKey: "value")
        }
    }
    #endif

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
        "volatileDomainForName:", "setVolatileDomain:forName:",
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

    /// Asks the preferences themselves, so it spells the call this many
    /// times: their search order, a flush that reaches the file, and a
    /// per-host value, which only they have. Its real suites are named by a
    /// path in a temporary folder (`realSuite`) and leave no file.
    static let asksThePreferences: [String: Int] = [directory + "PersistenceTests.swift": 4]

    /// How that file names and opens a real suite.
    static let realSuite: String = """
                let folder: URL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("napcat-real-suite-\\(UUID().uuidString)")
                let suite: String = folder.appendingPathComponent("suite").path
                let defaults: UserDefaults = UserDefaults(suite
        """ + "Name: suite)!\n"

    /// Opens none: its canaries quote the call as text, this many times.
    static let quotesTheCall: [String: Int] = [directory + "RemoteApprovalsStructureTests.swift": 6]

    /// The files that open theirs through the helper.
    static let moved: [String] = [
        "ChargeLimiterTests", "CloudKitRecordResultTests", "CompositeMessageSenderTests", "FinishAlertControllerTests",
        "LidGuardControllerTests", "LidGuardStructureTests", "LidLockControllerTests", "LidLockStructureTests",
        "MenuPanelPresentationTests", "MenuStateModelTests", "PairingPresentationTests", "PersistenceTests",
        "PhoneTransportPanelTests", "PhoneTransportStructureTests", "RemoteStopToggleTests", "ScaffoldTests",
        "ScreenLockControllerTests", "SettingsWindowTests", "UnpairRecordTests", "UpdateCheckControllerTests",
    ].map { directory + $0 + ".swift" }

    /// Opening a domain by name, or writing one by name without opening it
    /// (spelled split, so this file does not match itself).
    static let byName: [String] = [
        "\\bsuite" + "Name\\s*:",
        "\\bsetPersistent" + "Domain\\s*\\(",
        "\\bCFPreferences" + "Set\\w*\\s*\\(",
    ]

    /// Every test file by its path, in subfolders too, as written (comments
    /// too: no test file has a reason to spell the call).
    static func testSources(in root: URL = LidGuardStructureTests.repoRoot()) throws -> Sources {
        let folder = root.appendingPathComponent(directory)
        var sources: Sources = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: folder.path) where name.hasSuffix(".swift") {
            sources[directory + name] = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        }
        return sources
    }

    static func opensByName(_ text: String) -> Bool { callsByName(text) > 0 }

    /// How often `text` spells such a call.
    static func callsByName(_ text: String) -> Int {
        var count = 0
        for pattern in byName {
            var rest: Range<String.Index> = text.startIndex ..< text.endIndex
            while let call = text.range(of: pattern, options: .regularExpression, range: rest) {
                count += 1
                rest = call.upperBound ..< text.endIndex
            }
        }
        return count
    }

    /// How often each listed file spells the call; any other spells it never.
    static let listed: [String: Int] = quotesTheCall.merging(asksThePreferences) { $1 }

    /// The files that open one by name and are not on a list, and those that
    /// spell the call more or less often than listed.
    static func openers(_ sources: Sources) -> [String] {
        sources.filter { $0.key != helper && callsByName($0.value) != listed[$0.key] ?? 0 }.keys.sorted()
    }

    /// The files that ask the preferences themselves and do not open a real
    /// suite as `realSuite` does, or open one under a name of its own.
    static func suitesWithAFile(_ sources: Sources) -> [String] {
        asksThePreferences.keys.filter { path in
            let text: String = sources[path] ?? ""
            let opened: Int = text.components(separatedBy: "suite" + "Name:").count - 1
            let underThePath: Int = text.components(separatedBy: "UserDefaults(suite" + "Name: suite)!").count - 1
            return !text.contains(realSuite) || opened != underThePath
        }.sorted()
    }

    @Test func aTestFileOpensItsDefaultsThroughTheHelper() throws {
        let sources = try Self.testSources()
        #expect(sources.count > 100, "vacuity: the scan sees the whole suite")
        #expect(Self.opensByName(sources[Self.helper] ?? ""), "vacuity: the helper opens one by name")
        for path in Self.moved {
            #expect(sources[path]?.contains("ScratchDefaults()") == true, "vacuity: \(path)")
        }
        for path in Self.listed.keys { #expect(sources[path] != nil, "vacuity: \(path)") }
        let openers: [String] = Self.openers(sources)
        #expect(openers.isEmpty, "open a defaults domain by name, use ScratchDefaults (or spell the call more or less often than listed): \(openers)")
        let withAFile: [String] = Self.suitesWithAFile(sources)
        #expect(withAFile.isEmpty, "open a real suite not named by a path in a temporary folder: \(withAFile)")
    }

    /// The helper hands nothing on to the real suite it opens: opening it is
    /// its only use of `super`, and it opens no other. It names
    /// `UserDefaults` once, as its superclass. And it stops at a value that
    /// is no property list.
    @Test func theHelperOnlyOpensItsRealSuite() throws {
        let text: String = try #require(try Self.testSources()[Self.helper])
        let opened: Int = text.components(separatedBy: "super.init(suite" + "Name: suite)!").count - 1
        #expect(opened == 2)
        #expect(text.components(separatedBy: "super.").count - 1 == opened)
        #expect(text.contains("class ScratchDefaults: UserDefaults {"), "vacuity: its superclass")
        #expect(text.components(separatedBy: "UserDefaults").count - 1 == 1, "it opens no `UserDefaults(` of its own")
        #expect(!text.contains("CFPreferences"), "nor asks the preferences without one")
        #expect(text.contains("preconditionFailure(\"not a property list"), "it stops at a value that is none")
    }

    /// A file in a subfolder is read as any other.
    @Test func aFileInASubfolderIsScannedToo() throws {
        let root: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("napcat-test-sources-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let path: String = Self.directory + "Deeper/Still/ZZNewTests.swift"
        let file: URL = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("let zz = UserDefaults(suite" + "Name: name)").write(to: file, atomically: true, encoding: .utf8)
        #expect(Self.openers(try Self.testSources(in: root)) == [path])
    }

    /// Canary: each way of opening one by name, added to each moved file, to
    /// one that quotes the call and to a new one, is caught, and so are a
    /// listed file that spells the call less often than listed and a real
    /// suite under a plain name.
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
        for path in Self.moved + Self.quotesTheCall.keys + [Self.directory + "ZZNewTests.swift"] {
            let text: String = sources[path] ?? ""
            let clean: Sources = [path: text]
            try #require(Self.openers(clean).isEmpty, "canary baseline must be clean")
            for plant in plants {
                let changed: Sources = [path: text + "\n" + plant]
                #expect(Self.openers(changed).first == path, "canary '\(plant)' in \(path) must be caught")
            }
        }
        for path in Self.listed.keys {
            #expect(Self.openers([path: "let defaults = ScratchDefaults()"]) == [path], "a stale entry must be caught: \(path)")
        }
        for path in Self.asksThePreferences.keys {
            let text: String = try #require(sources[path])
            try #require(Self.suitesWithAFile([path: text]).isEmpty, "canary baseline must be clean")
            let plain: String = text.replacingOccurrences(of: "folder.appendingPathComponent(\"suite\").path",
                                                          with: "\"com.example.tests.suite\"")
            #expect(Self.suitesWithAFile([path: plain]) == [path], "a plain name must be caught: \(path)")
            let another: String = text.replacingOccurrences(of: "UserDefaults(\(label): suite)!\n                #expect",
                                                            with: "UserDefaults(\(label): \"com.example.tests\")!\n                #expect")
            #expect(Self.suitesWithAFile([path: another]) == [path], "so must another name opened: \(path)")
        }
    }
}
