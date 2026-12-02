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
/// and the log lint.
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
                              "IORegistryEntryCreateCFProperty", "CGGetOnlineDisplayList", "CGDisplayIsBuiltin"]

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
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.ownerFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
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
