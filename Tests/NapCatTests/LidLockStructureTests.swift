// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// Structural locks for locking when the lid closes (#309), read from the
/// four Mac targets by repository path: nothing of it exists in debugBattery
/// mode; the lid and display calls live in one file; the new files carry no
/// privileged surface and no second lock mechanism; a lid close takes the
/// lock icon's own path and never presents anything; the wiring points;
/// and the log lint. Then (#320) the display callback: one stored callback,
/// registered and removed with the lid, handing each change to the main
/// actor; one wait, the controller's live settle clock; and one fixed line
/// for a lid the display path cannot read. Then (#330) the display reader:
/// every display's three reads, answered with the lid lock's rule.
struct LidLockStructureTests {
    static let sourceFile = "Sources/NapCat/LidStateSource.swift"
    static let policyFile = "Sources/NapCat/LidLockPolicy.swift"
    static let controllerFile = "Sources/NapCat/LidLockController.swift"
    static let newFiles = [sourceFile, policyFile, controllerFile]
    static let menuFile = "Sources/NapCat/MenuContentView.swift"
    static let appFile = "Sources/NapCat/NapCatApp.swift"

    typealias Sources = [(name: String, text: String)]

    /// The four Mac targets, raw, by repository path.
    static func rawSources() throws -> Sources {
        try LidGuardStructureTests.rawScanSources(ApprovalChannelStructureTests.directories)
    }

    static func text(_ path: String, in sources: Sources) -> String {
        sources.first { $0.name == path }?.text ?? ""
    }

    static func mutate(_ sources: Sources, _ path: String, _ transform: (String) -> String) -> Sources {
        sources.map { $0.name == path ? ($0.name, transform($0.text)) : $0 }
    }

    static func occurrences(of token: String, in text: String) -> Int {
        text.components(separatedBy: token).count - 1
    }

    static func flat(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Absent in debugBattery mode

    /// `IOKitLidStateSource(` and `LidLockController(` are built once each,
    /// in the factory, after the debug predicate; the app reaches it through
    /// the factory alone, with its debugBattery flag.
    static func constructionFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let code: Sources = sources.map { ($0.name, LidGuardStructureTests.codeOnly($0.text)) }
        for token in ["IOKitLidStateSource(", "LidLockController("] {
            let sites: [String] = code.flatMap { Array(repeating: $0.name, count: occurrences(of: token, in: $0.text)) }
            if sites != [controllerFile] {
                failures.append("'\(token)' is built at \(sites) — expected once, in \(controllerFile)")
            }
        }
        let controller = text(controllerFile, in: code)
        guard let factory = LidGuardStructureTests.memberRange("static func makeIfEnabled(", in: controller) else {
            return failures + ["makeIfEnabled not found in \(controllerFile) — keep this lock updated"]
        }
        let body = controller[factory]
        let predicate = body.range(of: "guard LidLockPolicy.lidLockMayBeConstructed(debugBattery: debugBattery) else { return nil }")
        let source = body.range(of: "IOKitLidStateSource(")
        if let predicate, let source, predicate.upperBound <= source.lowerBound {
            // The predicate comes first.
        } else {
            failures.append("makeIfEnabled must check the debug predicate before building the lid source")
        }
        let app = flat(text(appFile, in: code))
        let call = "LidLockController.makeIfEnabled( debugBattery: isDebugBattery, defaults: defaults, "
            + "stayAwakeMirror: sleepController.observedMirror )"
        if occurrences(of: "LidLockController.makeIfEnabled(", in: app) != 1 || !app.contains(call) {
            failures.append("the app builds the lid lock once, through makeIfEnabled with its debugBattery flag")
        }
        return failures
    }

    @Test @MainActor func theLidLockIsAbsentInDebugSimulatorMode() throws {
        #expect(!LidLockPolicy.lidLockMayBeConstructed(debugBattery: true))
        // Never written, so nothing is left behind.
        let defaults = try #require(UserDefaults(suiteName: "com.muratalkan.napcat.tests.lidlock.structure.\(UUID().uuidString)"))
        #expect(LidLockController.makeIfEnabled(debugBattery: true, defaults: defaults,
                                                stayAwakeMirror: ObservedStayAwakeMirror()) == nil,
                "debugBattery mode must not construct the lid lock")
        // Outside it the factory builds one (a registry read); nothing is
        // watched until it is armed, which no test does to a live one.
        let live = try #require(LidLockController.makeIfEnabled(debugBattery: false, defaults: defaults,
                                                                stayAwakeMirror: ObservedStayAwakeMirror()))
        #expect(!live.isObserving)

        let sources = try Self.rawSources()
        #expect(Self.constructionFailures(sources).isEmpty, "\(Self.constructionFailures(sources))")
        let predicate = "guard LidLockPolicy.lidLockMayBeConstructed(debugBattery: debugBattery) else { return nil }"
        let mutants: [(String, Sources)] = [
            ("the factory without the predicate", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: predicate, with: "") }),
            ("a second lid source", Self.mutate(sources, Self.menuFile) { $0 + "\nlet zzSource = IOKitLidStateSource()" }),
            ("the app builds the controller", Self.mutate(sources, Self.appFile) {
                $0 + "\nlet zzLock = LidLockController(defaults: .standard, source: s, stayAwakeMirror: m)" }),
            ("the app ignores the debug flag", Self.mutate(sources, Self.appFile) {
                $0.replacingOccurrences(of: "LidLockController.makeIfEnabled(\n            debugBattery: isDebugBattery,",
                                        with: "LidLockController.makeIfEnabled(\n            debugBattery: false,") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.constructionFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - One owner for the lid and the display list

    static let ownedTokens = ["IOServiceAddInterestNotification", "IONotificationPortGetRunLoopSource", "AppleClamshellState",
                              "IORegistryEntryCreateCFProperty", "CGGetOnlineDisplayList", "CGDisplayIsBuiltin",
                              "CGDisplayVendorNumber", "CGDisplayModelNumber",
                              "CGDisplayRegisterReconfigurationCallback", "CGDisplayRemoveReconfigurationCallback"]

    /// Each token is named in the lid source alone (whole-line comments
    /// removed, so a string literal counts); the source delivers on the
    /// main run loop; no new file names the sleep source's own calls.
    static func ownerFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for token in ownedTokens {
            let files: [String] = sources.filter { LidGuardStructureTests.wholeLineCommentsRemoved($0.text).contains(token) }
                .map(\.name)
            if files != [sourceFile] {
                failures.append("'\(token)' is named in \(files) — only \(sourceFile) may name it")
            }
        }
        let source = LidGuardStructureTests.codeOnly(text(sourceFile, in: sources))
        if !source.contains("CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)") {
            failures.append("the lid source must deliver on the main run loop, in its common modes")
        }
        for file in newFiles {
            for token in ["IONotificationPortSetDispatchQueue", "IORegisterForSystemPower"]
            where text(file, in: sources).contains(token) {
                failures.append("'\(token)' in \(file) — it stays with the sleep source")
            }
        }
        return failures
    }

    @Test func theLidAndTheDisplayListHaveOneOwner() throws {
        let sources = try Self.rawSources()
        #expect(Self.ownerFailures(sources).isEmpty, "\(Self.ownerFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the clamshell key read in a second file", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nlet zzKey = \"AppleClamshellState\"" }),
            ("a display list read in the model", Self.mutate(sources, "Sources/NapCat/MenuStateModel.swift") {
                $0 + "\nlet zzCount = CGGetOnlineDisplayList(0, nil, nil)" }),
            ("a second interest registration", Self.mutate(sources, Self.appFile) {
                $0 + "\nlet zz = IOServiceAddInterestNotification(nil, 0, nil, nil, nil, nil)" }),
            ("delivery on a queue", Self.mutate(sources, Self.sourceFile) {
                $0.replacingOccurrences(of: "CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)",
                                        with: "IONotificationPortSetDispatchQueue(port, .main)") }),
            ("a display registration in the app", Self.mutate(sources, Self.appFile) {
                $0 + "\nlet zzDisplays = CGDisplayRegisterReconfigurationCallback(nil, nil)" }),
            ("a display removal in the controller", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nlet zzDisplays = CGDisplayRemoveReconfigurationCallback(nil, nil)" }),
            ("a vendor number read in the model", Self.mutate(sources, "Sources/NapCat/MenuStateModel.swift") {
                $0 + "\nlet zzVendor = CGDisplayVendorNumber(1)" }),
            ("a model number read in the policy", Self.mutate(sources, Self.policyFile) {
                $0 + "\nlet zzModel = CGDisplayModelNumber(1)" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.ownerFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The display reader (#330)

    static let readerHead = "nonisolated static func otherDisplayOnline() -> Bool? {"
    static let readerReads = "LidLockDisplayReading(isBuiltin: CGDisplayIsBuiltin(display) != 0, "
        + "vendor: CGDisplayVendorNumber(display), model: CGDisplayModelNumber(display))"
    static let readerAnswer = "return LidLockPolicy.anotherDisplayOnline(readings)"
    /// The reader's statements, in order, whitespace folded.
    static let readerStatements = [
        "guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }",
        "guard count > 0 else { return false }",
        "guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }",
        "let readings = displays.prefix(Int(count)).map { display in " + readerReads + " }",
        readerAnswer,
    ]
    static let controllerInput = "otherDisplayOnline: @escaping @MainActor () -> Bool? = IOKitLidStateSource.otherDisplayOnline,"

    /// The one reader reads, for every online display, its built-in flag and
    /// its monitor's vendor and model numbers, and answers with the lid
    /// lock's rule for them: a list that cannot be read is nil and an empty
    /// one is none; nothing else returns. Each of the three reads, and the
    /// rule, is named once in the lid source, in the reader; the
    /// controller's display input is the reader.
    static func readerFailures(source rawSource: String, controller rawController: String) -> [String] {
        var failures: [String] = []
        let code = LidGuardStructureTests.codeOnly(rawSource)
        for token in ["CGDisplayIsBuiltin(", "CGDisplayVendorNumber(", "CGDisplayModelNumber(", "LidLockPolicy.anotherDisplayOnline("]
        where occurrences(of: token, in: code) != 1 {
            failures.append("'\(token)' is named \(occurrences(of: token, in: code)) times in \(sourceFile) — expected once")
        }
        if let range = LidGuardStructureTests.memberRange(readerHead, in: code) {
            let body = flat(String(code[range]))
            var searchFrom = body.startIndex
            for statement in readerStatements {
                guard let found = body.range(of: statement, range: searchFrom..<body.endIndex) else {
                    failures.append("the reader lost, or moved, '\(statement)'")
                    continue
                }
                searchFrom = found.upperBound
            }
            let returns = occurrences(of: "return ", in: body)
            if returns != 4 {
                failures.append("the reader returns \(returns) ways — expected 4: nil twice, none for an empty list, the rule's answer")
            }
            for token in ["CGDisplayIsBuiltin(", "CGDisplayVendorNumber(", "CGDisplayModelNumber(", "LidLockPolicy.anotherDisplayOnline("]
            where !body.contains(token) {
                failures.append("'\(token)' is outside the reader")
            }
        } else {
            failures.append("otherDisplayOnline not found — keep this lock updated")
        }
        let controller = flat(LidGuardStructureTests.codeOnly(rawController))
        if occurrences(of: "IOKitLidStateSource.otherDisplayOnline", in: controller) != 1 || !controller.contains(controllerInput) {
            failures.append("the controller's display input is the reader, once")
        }
        return failures
    }

    @Test func theDisplayReaderReadsEveryDisplayAndAnswersWithTheRule() throws {
        let sources = try Self.rawSources()
        let source = Self.text(Self.sourceFile, in: sources)
        let controller = Self.text(Self.controllerFile, in: sources)
        #expect(Self.readerFailures(source: source, controller: controller).isEmpty,
                "\(Self.readerFailures(source: source, controller: controller))")
        let answerLine = "        " + Self.readerAnswer + "\n"
        let mutants: [(String, String, String)] = [
            ("the reader answers without the rule", source.replacingOccurrences(
                of: Self.readerAnswer, with: "return readings.contains { !$0.isBuiltin }"), controller),
            ("the built-in flag not read", source.replacingOccurrences(
                of: "isBuiltin: CGDisplayIsBuiltin(display) != 0", with: "isBuiltin: false"), controller),
            ("the vendor number not read", source.replacingOccurrences(
                of: "vendor: CGDisplayVendorNumber(display)", with: "vendor: 1"), controller),
            ("the model number not read", source.replacingOccurrences(
                of: "model: CGDisplayModelNumber(display)", with: "model: 1"), controller),
            ("an unreadable list counts as a display", source.replacingOccurrences(
                of: "guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }",
                with: "guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return true }"), controller),
            ("an unreadable second read counts as a display", source.replacingOccurrences(
                of: "guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }",
                with: "guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return true }"), controller),
            ("one display read for all", source.replacingOccurrences(
                of: "displays.prefix(Int(count)).map { display in", with: "displays.prefix(1).map { display in"), controller),
            ("a second way to answer", source.replacingOccurrences(
                of: answerLine, with: "        if readings.count > 1 { return true }\n" + answerLine), controller),
            ("a vendor number read outside the reader", source + "\nfunc zz() -> UInt32 { CGDisplayVendorNumber(1) }", controller),
            ("a second rule call", source + "\nfunc zz() -> Bool { LidLockPolicy.anotherDisplayOnline([]) }", controller),
            ("the controller's input bypasses the reader", source, controller.replacingOccurrences(
                of: "= IOKitLidStateSource.otherDisplayOnline,", with: "= { false },")),
        ]
        for (name, mutantSource, mutantController) in mutants {
            #expect(mutantSource != source || mutantController != controller, "canary '\(name)' did not apply")
            #expect(!Self.readerFailures(source: mutantSource, controller: mutantController).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The display callback (#320)

    static let callbackHead = "private nonisolated static let displayReconfigured: CGDisplayReconfigurationCallBack = {"
    static let registerCall = "CGDisplayRegisterReconfigurationCallback(Self.displayReconfigured, nil)"
    static let removeCall = "CGDisplayRemoveReconfigurationCallback(Self.displayReconfigured, nil)"
    static let hop = "Task { @MainActor in IOKitLidStateSource.displayWatcher?.deliverDisplayChange() }"

    /// The lid source names one stored display callback, at its declaration,
    /// its one registration and its one removal, each with nil user data.
    /// The registration is in `start`, after the lid's interest registration
    /// succeeded and before the watcher is set; the removal is in `stop`,
    /// with the watcher cleared, before the lid teardown. The callback hands
    /// each change to the main actor with a task and holds no pointer, no
    /// retain and no assumed isolation.
    static func displayCallbackFailures(_ rawSource: String) -> [String] {
        var failures: [String] = []
        let code = LidGuardStructureTests.codeOnly(rawSource)
        let counts: [(String, Int)] = [("CGDisplayRegisterReconfigurationCallback(", 1), ("CGDisplayRemoveReconfigurationCallback(", 1),
                                       ("displayReconfigured", 3), (callbackHead, 1), (registerCall, 1), (removeCall, 1)]
        for (token, count) in counts where occurrences(of: token, in: code) != count {
            failures.append("'\(token)' is named \(occurrences(of: token, in: code)) times — expected \(count)")
        }
        guard let head = code.range(of: "final class IOKitLidStateSource") else {
            return failures + ["IOKitLidStateSource not found — keep this lock updated"]
        }
        let body = String(code[head.lowerBound...])
        if let range = LidGuardStructureTests.memberRange("func start(", in: body) {
            let start = body[range]
            if let interest = start.range(of: "guard result == KERN_SUCCESS else {"), let register = start.range(of: registerCall),
               let watcher = start.range(of: "Self.displayWatcher = self") {
                if register.lowerBound < interest.upperBound || watcher.lowerBound < register.upperBound {
                    failures.append("start registers the display callback after the lid's interest registration, then sets the watcher")
                }
            } else {
                failures.append("start lost its interest check, its display registration or its watcher")
            }
        } else {
            failures.append("start not found — keep this lock updated")
        }
        if let range = LidGuardStructureTests.memberRange("func stop()", in: body) {
            let stop = body[range]
            if let remove = stop.range(of: removeCall), let cleared = stop.range(of: "Self.displayWatcher = nil"),
               let teardown = stop.range(of: "IOObjectRelease(notifier)") {
                if teardown.lowerBound < remove.upperBound || teardown.lowerBound < cleared.upperBound {
                    failures.append("stop removes the display callback and clears the watcher before the lid teardown")
                }
            } else {
                failures.append("stop lost its display removal, its watcher reset or its teardown")
            }
        } else {
            failures.append("stop not found — keep this lock updated")
        }
        if let range = LidGuardStructureTests.memberRange(callbackHead, in: body) {
            let callback = body[range]
            if !callback.contains(hop) {
                failures.append("the display callback hands each change to the main actor with a task")
            }
            for token in ["assumeIsolated", "Unmanaged", "Opaque", "Pointer", "unsafe", "Self."] where callback.contains(token) {
                failures.append("'\(token)' in the display callback — it holds no pointer and names its type")
            }
        } else {
            failures.append("the stored display callback not found — keep this lock updated")
        }
        return failures
    }

    @Test func theDisplayCallbackIsOneStoredCallbackRegisteredWithTheLid() throws {
        let sources = try Self.rawSources()
        let source = Self.text(Self.sourceFile, in: sources)
        #expect(Self.displayCallbackFailures(source).isEmpty, "\(Self.displayCallbackFailures(source))")
        let registerLine = "        let displayResult = " + Self.registerCall + "\n"
        let teardown = "        IOObjectRelease(notifier)\n"
        let mutants: [(String, String)] = [
            ("the removal names a second closure", source.replacingOccurrences(
                of: Self.removeCall, with: "CGDisplayRemoveReconfigurationCallback({ _, _, _ in }, nil)")),
            ("a registration with user data", source.replacingOccurrences(
                of: Self.registerCall,
                with: "CGDisplayRegisterReconfigurationCallback(Self.displayReconfigured, Unmanaged.passUnretained(self).toOpaque())")),
            ("a second registration", source + "\nfunc zz() { CGDisplayRegisterReconfigurationCallback(nil, nil) }"),
            ("the registration before the lid's", source.replacingOccurrences(of: registerLine, with: "")
                .replacingOccurrences(of: "        guard !isRunning else {\n", with: registerLine + "        guard !isRunning else {\n")),
            ("the removal after the lid teardown", source.replacingOccurrences(of: "        " + Self.removeCall + "\n", with: "")
                .replacingOccurrences(of: teardown, with: teardown + "        " + Self.removeCall + "\n")),
            ("the removal outside stop", source.replacingOccurrences(of: "        " + Self.removeCall + "\n", with: "")
                + "\nfunc zz() { " + Self.removeCall + " }"),
            ("assumed isolation in the callback", source.replacingOccurrences(
                of: Self.hop, with: "MainActor.assumeIsolated { IOKitLidStateSource.displayWatcher?.deliverDisplayChange() }")),
            ("the watcher set before the registration", source.replacingOccurrences(of: "        Self.displayWatcher = self\n", with: "")
                .replacingOccurrences(of: registerLine, with: "        Self.displayWatcher = self\n" + registerLine)),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != source, "canary '\(name)' did not apply")
            #expect(!Self.displayCallbackFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - One wait (#320)

    /// One task sleep in the three lid-lock files, raw text: the
    /// controller's live settle clock.
    static func sleepFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for file in newFiles {
            let found = occurrences(of: "Task.sleep(", in: text(file, in: sources))
            let expected = file == controllerFile ? 1 : 0
            if found != expected {
                failures.append("'Task.sleep(' is named \(found) times in \(file) — expected \(expected)")
            }
        }
        let controller = LidGuardStructureTests.codeOnly(text(controllerFile, in: sources))
        if let range = LidGuardStructureTests.memberRange("static let liveSettleClock: LidLockSettleClock = {", in: controller) {
            if !controller[range].contains("try? await Task.sleep(for: .seconds(delay))") {
                failures.append("the task sleep is the live settle clock's")
            }
        } else {
            failures.append("liveSettleClock not found in \(controllerFile) — keep this lock updated")
        }
        return failures
    }

    @Test func theOnlyWaitIsTheLiveSettleClock() throws {
        let sources = try Self.rawSources()
        #expect(Self.sleepFailures(sources).isEmpty, "\(Self.sleepFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("a sleep in the source", Self.mutate(sources, Self.sourceFile) {
                $0 + "\nfunc zz() async { try? await Task.sleep(for: .seconds(1)) }" }),
            ("a second sleep in the controller", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nfunc zz() async { try? await Task.sleep(nanoseconds: 1) }" }),
            ("the live clock without its sleep", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "try? await Task.sleep(for: .seconds(delay))", with: "await Task.yield()") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.sleepFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - An unreadable lid on the display path (#320)

    static let unreadableLidLine = "Self.logger.error(\"lid lock: displays changed — lid unreadable, not locking\")"

    /// The display path reads the lid through one helper, whose one nil
    /// (no reading now and none before) logs one fixed line first. A
    /// display change and the end of its window both read the lid through
    /// it, never the source or the last reading directly.
    static func unreadableLidFailures(_ rawController: String) -> [String] {
        var failures: [String] = []
        let code = LidGuardStructureTests.codeOnly(rawController)
        let lines = occurrences(of: unreadableLidLine, in: code)
        if lines != 1 {
            failures.append("the unreadable-lid line is logged \(lines) times — expected once")
        }
        guard let range = LidGuardStructureTests.memberRange("private func displayPathLid() -> LidState? {", in: code) else {
            return failures + ["displayPathLid not found — keep this lock updated"]
        }
        let helper = flat(String(code[range]))
        let logged = "guard let lid = source.currentState() ?? lastState else { " + unreadableLidLine + " return nil } return lid"
        if !helper.contains(logged) {
            failures.append("displayPathLid logs the fixed line before its one nil")
        }
        let reads = [("private func displaysChanged()", "guard displayPathLid() == .closed else { return }"),
                     ("private func settleEnded(", "guard let lid = displayPathLid() else { return }")]
        for (member, read) in reads {
            guard let body = LidGuardStructureTests.memberRange(member, in: code).map({ flat(String(code[$0])) }) else {
                failures.append("\(member) not found — keep this lock updated")
                continue
            }
            if !body.contains(read) {
                failures.append("\(member) reads the lid through displayPathLid")
            }
            for token in ["currentState()", "lastState"] where body.contains(token) {
                failures.append("'\(token)' in \(member) — the lid is read through displayPathLid")
            }
        }
        return failures
    }

    @Test func anUnreadableLidOnTheDisplayPathIsLogged() throws {
        let sources = try Self.rawSources()
        let controller = Self.text(Self.controllerFile, in: sources)
        #expect(Self.unreadableLidFailures(controller).isEmpty, "\(Self.unreadableLidFailures(controller))")
        let logLine = "            " + Self.unreadableLidLine + "\n"
        let mutants: [(String, String)] = [
            ("the line dropped", controller.replacingOccurrences(of: logLine, with: "")),
            ("the line logged twice", controller + "\nfunc zz() { " + Self.unreadableLidLine + " }"),
            ("the line on the readable branch", controller.replacingOccurrences(of: logLine, with: "")
                .replacingOccurrences(of: "        return lid\n", with: "        " + Self.unreadableLidLine + "\n        return lid\n")),
            ("the change reads the lid directly", controller.replacingOccurrences(
                of: "guard displayPathLid() == .closed else { return }",
                with: "guard (source.currentState() ?? lastState) == .closed else { return }")),
            ("the end reads the lid directly", controller.replacingOccurrences(
                of: "guard let lid = displayPathLid() else { return }",
                with: "guard let lid = source.currentState() ?? lastState else { return }")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != controller, "canary '\(name)' did not apply")
            #expect(!Self.unreadableLidFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - No privileged surface, no second lock

    static let loweredBans = ["sudo", "smc", "pmset", "disablesleep"]
    static let exactBans = ["Process(", "posix_spawn", "dlopen", "dlsym", "SACLockScreenImmediate", "login.framework",
                            ".lockScreen(", "Timer", "DispatchQueue", "asyncAfter", "URLSession", "NSAlert", "runModal"]

    /// The new files never elevate, spawn, resolve or call the lock, start
    /// a timer or a queue, touch the network or present an alert; the
    /// privileged surface stays at eight commands.
    @Test func theNewFilesCarryNoPrivilegedSurfaceAndNoSecondLock() throws {
        let sources = try Self.rawSources()
        for file in Self.newFiles {
            let raw = Self.text(file, in: sources)
            #expect(!raw.isEmpty, "vacuity: \(file) is read")
            for token in Self.loweredBans where raw.lowercased().contains(token) {
                Issue.record("'\(token)' in \(file)")
            }
            for token in Self.exactBans where raw.contains(token) {
                Issue.record("'\(token)' in \(file)")
            }
        }
        #expect(PrivilegedCommand.allCases.count == 8)
        // The lock mechanism stays in its one file.
        let lock = Self.text("Sources/NapCat/ScreenLockController.swift", in: sources)
        #expect(lock.contains("dlsym(handle, lockSymbolName)"), "vacuity: the mechanism is where it was")
    }

    // MARK: - A lid close takes the lock icon's path, and presents nothing

    /// One request site per origin; the outcome is recorded before the
    /// origin guard, and the guard comes before the alert, so a lid close
    /// never presents anything.
    static func lockPathFailures(_ menu: String) -> [String] {
        var failures: [String] = []
        let code = LidGuardStructureTests.codeOnly(menu)
        for site in ["lockScreen(origin: .lidClose)", "lockScreen(origin: .button)"] where occurrences(of: site, in: code) != 1 {
            failures.append("'\(site)' must appear exactly once")
        }
        let flatCode = flat(code)
        for wiring in ["model.requestLockScreen = { [weak self] in self?.lockScreen(origin: .button) }",
                       "lidLock?.setLockHooks(request: { [weak self] in self?.lockScreen(origin: .lidClose) }, "
                           + "inFlight: { [weak self] in self?.lockCommandInFlight ?? false })"]
        where !flatCode.contains(wiring) {
            failures.append("the lock path's wiring changed: \(wiring)")
        }
        guard let range = LidGuardStructureTests.memberRange("private func handleLockOutcome(", in: code) else {
            return failures + ["handleLockOutcome not found — keep this lock updated"]
        }
        let body = code[range]
        guard let record = body.range(of: "lidLock?.record(outcome, origin: origin)"),
              let guardButton = body.range(of: "guard origin == .button else { return }"),
              let alert = body.range(of: "presentLockFailureAlert(")
        else {
            return failures + ["handleLockOutcome lost its record, its origin guard or its alert"]
        }
        if !(record.upperBound <= guardButton.lowerBound && guardButton.upperBound <= alert.lowerBound) {
            failures.append("handleLockOutcome must record, then return for a lid close, then present")
        }
        return failures
    }

    @Test func aLidCloseTakesTheLockIconsPathAndPresentsNothing() throws {
        let sources = try Self.rawSources()
        let menu = Self.text(Self.menuFile, in: sources)
        #expect(Self.lockPathFailures(menu).isEmpty, "\(Self.lockPathFailures(menu))")
        let guardLine = "        guard origin == .button else { return }\n"
        let mutants: [(String, String)] = [
            ("the origin guard after the alert", menu.replacingOccurrences(of: guardLine, with: "")
                .replacingOccurrences(of: "            presentLockFailureAlert(detail)\n",
                                      with: "            presentLockFailureAlert(detail)\n" + guardLine)),
            ("no origin guard", menu.replacingOccurrences(of: guardLine, with: "")),
            ("a second lid request", menu + "\nfunc zz() { lockScreen(origin: .lidClose) }"),
            ("the lid hook on the button's origin", menu.replacingOccurrences(
                of: "request: { [weak self] in self?.lockScreen(origin: .lidClose) }",
                with: "request: { [weak self] in self?.lockScreen(origin: .button) }")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != menu, "canary '\(name)' did not apply")
            #expect(!Self.lockPathFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - Wiring points

    /// Armed at launch after the menu is wired, on every menu open and when
    /// Settings becomes key (after the lid guard), on every Stay Awake change
    /// (after the finish alert's reconcile); disarmed in the shutdown revert.
    static func wiringFailures(app rawApp: String, menu rawMenu: String) -> [String] {
        var failures: [String] = []
        let app = LidGuardStructureTests.codeOnly(rawApp)
        if !app.contains("lidLock: lidLock,") { failures.append("the menu is not handed the lid lock") }
        if let wired = app.range(of: "statusItemController = StatusItemController(menuContent: menuContent)"),
           let armed = app.range(of: "lidLock?.refreshArming()") {
            if armed.lowerBound < wired.upperBound { failures.append("the lid lock is armed before the menu is wired") }
        } else {
            failures.append("the launch arming or the menu wiring is missing")
        }
        if let revert = LidGuardStructureTests.memberRange("private func revertStayAwakeIfNeeded(", in: app) {
            if !app[revert].contains("lidLock?.disarmForShutdown()") { failures.append("the shutdown revert does not disarm it") }
        } else {
            failures.append("revertStayAwakeIfNeeded not found — keep this lock updated")
        }
        let menu = LidGuardStructureTests.codeOnly(rawMenu)
        if let start = menu.range(of: "sleep.onObservedStateChange = {"),
           let end = menu.range(of: "limiter.onChange", range: start.upperBound..<menu.endIndex) {
            let handler = menu[start.upperBound..<end.lowerBound]
            let order = ["self?.finishAlert?.reconcile()", "self?.lidLock?.refreshArming()", "self?.model.refresh()"]
                .compactMap { handler.range(of: $0)?.lowerBound }
            if order.count != 3 || order != order.sorted() {
                failures.append("a Stay Awake change must reconcile the finish alert, then re-arm the lid lock, then refresh")
            }
        } else {
            failures.append("the Stay Awake handler is missing")
        }
        for function in ["func menuWillOpen(", "private func settingsWindowBecameKey("] {
            guard let range = LidGuardStructureTests.memberRange(function, in: menu) else {
                failures.append("\(function) not found")
                continue
            }
            let body = menu[range]
            if let guardRefresh = body.range(of: "lidGuard?.refreshArming()"), let lockRefresh = body.range(of: "lidLock?.refreshArming()") {
                if lockRefresh.lowerBound < guardRefresh.upperBound { failures.append("\(function) re-arms the lid lock too early") }
            } else {
                failures.append("\(function) does not re-arm the lid lock")
            }
        }
        if !flat(menu).contains("lidLock?.setChangeHandler { [weak self] in self?.model.refresh() }") {
            failures.append("the lid lock's changes do not republish")
        }
        return failures
    }

    @Test func theLidLockIsArmedAtEveryWiringPoint() throws {
        let sources = try Self.rawSources()
        let app = Self.text(Self.appFile, in: sources)
        let menu = Self.text(Self.menuFile, in: sources)
        #expect(Self.wiringFailures(app: app, menu: menu).isEmpty, "\(Self.wiringFailures(app: app, menu: menu))")
        let mutants: [(String, String, String)] = [
            ("no shutdown disarm", app.replacingOccurrences(of: "lidLock?.disarmForShutdown()", with: ""), menu),
            ("no launch arming", app.replacingOccurrences(of: "        lidLock?.refreshArming()\n", with: ""), menu),
            ("no Stay Awake re-arm", app, menu.replacingOccurrences(of: "            self?.lidLock?.refreshArming()\n", with: "")),
            ("no menu-open re-arm", app, menu.replacingOccurrences(of: "        lidLock?.refreshArming()\n        // Track C", with: "        // Track C")),
        ]
        for (name, mutantApp, mutantMenu) in mutants {
            #expect(mutantApp != app || mutantMenu != menu, "canary '\(name)' did not apply")
            #expect(!Self.wiringFailures(app: mutantApp, menu: mutantMenu).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - Logs

    /// The new files pass the lid guard's log lint as it is (one line per
    /// call, one logger, every interpolation annotated, no secret), and
    /// every line they log is a fixed "lid lock:" code.
    @Test func theNewFilesPassTheLogLint() throws {
        let sources = try Self.rawSources()
        var calls = 0
        for file in Self.newFiles {
            let code = LidGuardStructureTests.codeOnly(Self.text(file, in: sources))
            let failures = LidGuardStructureTests.logLintFailures(code, file: file)
            #expect(failures.isEmpty, "\(failures)")
            for call in LidGuardStructureTests.logCalls(in: code) {
                calls += 1
                #expect(call.text.contains("(\"lid lock: "), "a fixed lid-lock code: \(call.text)")
            }
        }
        #expect(calls >= 8, "vacuity: only \(calls) log calls read")
    }
}
