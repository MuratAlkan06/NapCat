// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat

/// Alert-channel healing (issue #23) — structural locks for the connectivity
/// interface, each canary-proven in-suite (a mutated copy of the shipped
/// source must trip the rule; a comment naming the token must not):
/// - the Network framework is confined to ONE file, `ConnectivityMonitor.swift`
///   in Sources/NapCat, across all four Mac targets (#260);
/// - every Swift file name of the four Mac targets is in one target only (#260);
/// - that monitor watches EVERY interface (never Wi-Fi only), builds a fresh
///   monitor inside `start`, and delivers off the main queue;
/// - the simulator is structurally isolated (zero imports, no I/O tokens);
/// - each implementation has ONE construction site — the startup swap;
/// - nothing in the subsystem schedules anything (zero wakeups disarmed);
/// - the "connectivity" log category carries fixed words only — no topic,
///   URL, network name, interface name or address.
struct ConnectivityStructureTests {
    static let interfaceFile = "ConnectivityInterface.swift"
    static let monitorFile = "ConnectivityMonitor.swift"
    static let simulatorFile = "ConnectivitySimulator.swift"
    static let connectivityFiles = [interfaceFile, monitorFile, simulatorFile]

    static func sources() throws -> [(name: String, text: String)] {
        try LidGuardStructureTests.swiftSources()
    }

    static func raw(_ file: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent(file), encoding: .utf8)
    }

    /// Replaces `name`'s text in a copy of `sources`.
    static func mutate(_ sources: [(name: String, text: String)], _ name: String,
                       _ transform: (String) -> String) -> [(name: String, text: String)] {
        sources.map { $0.name == name ? ($0.name, transform($0.text)) : $0 }
    }

    // MARK: - Network framework confinement

    /// Tokens that reach the Network framework. Matched case-sensitively in
    /// comment-stripped code.
    static let networkTokens = ["import Network", "NWPath", "NWInterface", "NWConnection", "NWEndpoint",
                                "NWParameters", "NWBrowser", "NWListener", "nw_path", "nw_connection"]

    /// The Mac target of a file named as
    /// `ApprovalChannelStructureTests.pathSources` names it: the folder of a
    /// path, Sources/NapCat for a bare file name.
    static func macTarget(of name: String) -> String {
        name.contains("/") ? name.split(separator: "/").dropLast().joined(separator: "/") : "Sources/NapCat"
    }

    /// The four Mac targets (`ApprovalChannelStructureTests.directories`) of
    /// which `sources` holds no file. A lock over the four targets fails for
    /// each: it would be vacuous there.
    static func unreadTargets(_ sources: [(name: String, text: String)]) -> [String] {
        ApprovalChannelStructureTests.directories.filter { directory in
            !sources.contains { macTarget(of: $0.name) == directory }
        }
    }

    /// `sources`: `ApprovalChannelStructureTests.pathSources()` (#260). The
    /// lock reads all four Mac targets as the URL-loading and CloudKit import
    /// locks read them: Sources/NapCat by file name, the other three by path.
    /// So `monitorFile` names the Sources/NapCat file alone, a file of that
    /// name in another target is held to the ban and named by its path, and
    /// a target with no file read fails the lock.
    static func networkConfinementFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for (name, text) in sources where name != monitorFile {
            for token in networkTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — the Network framework stays in \(monitorFile) in Sources/NapCat")
            }
        }
        for directory in unreadTargets(sources) {
            failures.append("no file of \(directory) read — the confinement lint would be vacuous")
        }
        let monitor = sources.first { $0.name == monitorFile }?.text ?? ""
        for token in ["import Network", "NWPathMonitor()"] where !monitor.contains(token) {
            failures.append("'\(token)' not found in \(monitorFile) — the confinement lint would be vacuous")
        }
        return failures
    }

    @Test func theNetworkFrameworkIsConfinedToTheMonitorFile() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.networkConfinementFailures(sources).isEmpty, "\(Self.networkConfinementFailures(sources))")
        // #260: the lock reads every file of the four Mac targets, the other
        // three by path, and the monitor once, by its file name.
        let fourTargets = try ApprovalChannelStructureTests.sources()
        let fileNames: [String] = sources.map { String($0.name.split(separator: "/").last ?? "") }
        let readNames: [String] = fourTargets.map { $0.name }
        #expect(sources.count == fourTargets.count && fileNames == readNames,
                "vacuity: the lock reads every file of the four targets")
        let readTargets: Set<String> = Set(sources.map { Self.macTarget(of: $0.name) })
        #expect(Self.unreadTargets(sources).isEmpty && readTargets == Set(ApprovalChannelStructureTests.directories),
                "vacuity: each of the four Mac targets is read")
        let monitorReads: Int = sources.filter { $0.name == Self.monitorFile }.count
        #expect(monitorReads == 1, "vacuity: the monitor is read once, by its file name")

        let canaries: [(String, [(name: String, text: String)])] = [
            ("controller builds a monitor", Self.mutate(sources, "FinishAlertController.swift") {
                $0 + "\nlet m = NWPathMonitor()" }),
            ("interface imports Network", Self.mutate(sources, Self.interfaceFile) { "import Network\n" + $0 }),
            ("simulator names a path", Self.mutate(sources, Self.simulatorFile) { $0 + "\nlet p: NWPath? = nil" }),
            ("app reads an interface", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet i: NWInterface? = nil" }),
            ("monitor loses its import", Self.mutate(sources, Self.monitorFile) {
                $0.replacingOccurrences(of: "import Network", with: "") }),
        ]
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.networkConfinementFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Negative control: a comment may name the framework.
        let commented = Self.mutate(sources, Self.interfaceFile) { $0 + "\n// never NWPathMonitor, import Network" }
        #expect(Self.networkConfinementFailures(commented.map {
            ($0.name, LidGuardStructureTests.codeOnly($0.text))
        }).isEmpty)

        // #260: the framework in a file of each other target, and in a new
        // file there, is named by the file's path.
        typealias Sources = ApprovalChannelStructureTests.Sources
        func atTop(_ path: String, _ line: String) -> (String, Sources) { (path, Self.mutate(sources, path) { line + $0 }) }
        func atEnd(_ path: String, _ line: String) -> (String, Sources) { (path, Self.mutate(sources, path) { $0 + "\n" + line }) }
        let newFile: String = "Sources/NapCatWire/ZZPathWatch.swift"
        let elsewhere: [(String, Sources)] = [
            atTop("Sources/NapCatSeam/SeamSocket.swift", "import Network\n"),
            atTop("Sources/NapCatChannel/ChannelServer.swift", "@preconcurrency import Network\n"),
            atEnd("Sources/NapCatChannel/ChannelRelay.swift", "let zz: NWConnection? = nil"),
            atEnd("Sources/NapCatWire/ApprovalWire.swift", "let zz = nw_path_monitor_create()"),
            (newFile, ApprovalChannelStructureTests.inserting(sources, newFile, "import Network\nlet zz = NWPathMonitor()\n")),
        ]
        for (path, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary at \(path) did not apply")
            #expect(ApprovalChannelStructureTests.names(Self.networkConfinementFailures(mutant), path),
                    "canary at \(path) was NOT named by the Network lock")
        }
        // A file under the monitor's name in each other target is not the
        // monitor: one holding the framework, or the monitor's own text, is
        // named by its path, alone, and the monitor stays the one file let
        // through.
        let monitorText: String = ApprovalChannelStructureTests.text(Self.monitorFile, in: sources)
        let namesakes: [String] = ApprovalChannelStructureTests.namesakes(of: Self.monitorFile)
        #expect(namesakes.count == 3 && namesakes.allSatisfy { $0.contains("/") }, "vacuity: a namesake in each other target, by path")
        let plants: [(kind: String, text: String)] = [("the framework", "import Network\nlet zz = NWPathMonitor()\n"),
                                                       ("the monitor's twin", monitorText)]
        for path in namesakes {
            for (kind, text) in plants {
                let mutant: Sources = ApprovalChannelStructureTests.inserting(sources, path, text)
                let failures: [String] = Self.networkConfinementFailures(mutant)
                let named: String = " in " + path + " —"
                #expect(mutant.count == sources.count + 1, "canary '\(kind)' at \(path) did not apply")
                #expect(!failures.isEmpty && failures.allSatisfy { $0.contains(named) },
                        "canary '\(kind)' at \(path) was NOT named alone: \(failures)")
            }
        }
        // A read that leaves a target out fails, naming it: Sources/NapCat
        // read alone, and each other target left out in turn.
        let napCatOnly: [String] = Self.networkConfinementFailures(try LidGuardStructureTests.swiftSources())
        let unread: [String] = LidGuardStructureTests.networkingOtherTargets.map {
            "no file of \($0) read — the confinement lint would be vacuous"
        }
        #expect(unread.count == 3 && napCatOnly == unread, "the Sources/NapCat-only read was NOT caught: \(napCatOnly)")
        for directory in LidGuardStructureTests.networkingOtherTargets {
            let leftOut: [String] = Self.networkConfinementFailures(sources.filter { Self.macTarget(of: $0.name) != directory })
            #expect(leftOut == ["no file of \(directory) read — the confinement lint would be vacuous"],
                    "a read without \(directory) was NOT caught: \(leftOut)")
        }
    }

    // MARK: - A Swift file name belongs to one Mac target

    /// Every Swift file name of the four Mac targets is in one target only
    /// (#260), so a file name names one file:
    /// `ApprovalChannelStructureTests.sources()`, which names every file by
    /// its file name, holds each name once, and a lock that finds a file in
    /// it by name finds that one file. A second file under a name in use is
    /// a deliberate amendment of this lock, never a quiet addition.
    /// `sources`: `ApprovalChannelStructureTests.pathSources()`; a target with
    /// no file read fails the lock.
    static func fileNameCollisionFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var targets: [String: [String]] = [:]
        var order: [String] = []
        for (name, _) in sources {
            let file = String(name.split(separator: "/").last ?? "")
            if targets[file] == nil { order.append(file) }
            targets[file, default: []].append(macTarget(of: name))
        }
        var failures: [String] = []
        for file in order {
            let holders: [String] = targets[file] ?? []
            if holders.count > 1 {
                failures.append("'\(file)' in \(holders.joined(separator: " and ")) — a Swift file name belongs to one Mac target")
            }
        }
        for directory in unreadTargets(sources) {
            failures.append("no file of \(directory) read — the file-name lint would be vacuous")
        }
        return failures
    }

    @Test func everySwiftFileNameIsInOneMacTargetOnly() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.fileNameCollisionFailures(sources).isEmpty, "\(Self.fileNameCollisionFailures(sources))")
        let fourTargets = try ApprovalChannelStructureTests.sources()
        #expect(sources.count == fourTargets.count && Self.unreadTargets(sources).isEmpty,
                "vacuity: the lock reads every file of the four targets")
        // A file under each name in use, in each target but its own, is
        // named with the two targets that hold the name, and alone.
        var planted: Int = 0
        for (name, _) in sources {
            let file = String(name.split(separator: "/").last ?? "")
            for path in ApprovalChannelStructureTests.namesakes(of: name) {
                let holders: [String] = ApprovalChannelStructureTests.directories.filter {
                    $0 == Self.macTarget(of: name) || $0 == Self.macTarget(of: path)
                }
                let expected: String = "'\(file)' in \(holders.joined(separator: " and ")) — a Swift file name belongs to one Mac target"
                let failures: [String] = Self.fileNameCollisionFailures(ApprovalChannelStructureTests.inserting(sources, path, ""))
                #expect(holders.count == 2 && failures == [expected], "a second \(file) at \(path) was NOT named: \(failures)")
                planted += 1
            }
        }
        let wanted: Int = 3 * sources.count
        #expect(planted == wanted, "vacuity: a namesake of every file in each other target")
        // Over-match: a new name, in each of the four targets, is not a
        // second file of any name.
        for directory in ApprovalChannelStructureTests.directories {
            let path: String = directory == "Sources/NapCat" ? "ZZFreshName.swift" : directory + "/ZZFreshName.swift"
            let fresh: [String] = Self.fileNameCollisionFailures(ApprovalChannelStructureTests.inserting(sources, path, ""))
            #expect(fresh.isEmpty, "over-match: a new name at \(path): \(fresh)")
        }
        // A read that leaves a target out fails, naming it.
        let napCatOnly: [String] = Self.fileNameCollisionFailures(try LidGuardStructureTests.swiftSources())
        let unread: [String] = LidGuardStructureTests.networkingOtherTargets.map {
            "no file of \($0) read — the file-name lint would be vacuous"
        }
        #expect(unread.count == 3 && napCatOnly == unread, "the Sources/NapCat-only read was NOT caught: \(napCatOnly)")
    }

    // MARK: - All interfaces, fresh per start, off the main queue

    /// Interface restrictions and interface reads: the monitor never narrows
    /// itself to one kind of interface and never looks at which one is up.
    static let interfaceRestrictionTokens = ["requiredInterfaceType", "prohibitedInterfaceTypes", ".wifi",
                                             ".wiredEthernet", ".cellular", ".loopback", ".other",
                                             "usesInterfaceType", "availableInterfaces", "NWInterface",
                                             "gateways", "localEndpoint", "remoteEndpoint"]

    static func monitorShapeFailures(_ monitorSource: String) -> [String] {
        var failures: [String] = []
        let code = LidGuardStructureTests.codeOnly(monitorSource)
        for token in interfaceRestrictionTokens where code.contains(token) {
            failures.append("'\(token)' in \(monitorFile) — the path monitor watches every interface and names none")
        }
        let constructions = code.components(separatedBy: "NWPathMonitor(").count - 1
        if constructions != 1 { failures.append("NWPathMonitor( appears \(constructions)× — expected exactly one site") }
        if !code.contains("NWPathMonitor()") { failures.append("the path monitor must be built with no interface type") }
        // Fresh per arm cycle: the one construction sits INSIDE `start`.
        if let start = code.range(of: "func start("), let stop = code.range(of: "func stop(") {
            let body = code[start.upperBound..<max(start.upperBound, stop.lowerBound)]
            if !body.contains("NWPathMonitor()") {
                failures.append("NWPathMonitor() is not built inside start — a cancelled monitor is terminal")
            }
            let stopTail = code[stop.upperBound...]
            let stopBody = stopTail[..<(stopTail.range(of: "\n    }\n")?.lowerBound ?? stopTail.endIndex)]
            if !stopBody.contains(".cancel()") { failures.append("stop must cancel the monitor") }
        } else {
            failures.append("start / stop not found in \(monitorFile)")
        }
        // Delivered on the private serial queue, never main.
        for token in [".main", "MainActor"] where code.contains(token) {
            failures.append("'\(token)' in \(monitorFile) — path updates are delivered off the main queue")
        }
        if !code.contains("fresh.start(queue: queue)") { failures.append("the monitor must start on its private queue") }
        return failures
    }

    @Test func theRealMonitorWatchesEveryInterfaceFreshAndOffMain() throws {
        let source = try Self.raw(Self.monitorFile)
        #expect(source.contains("final class PathConnectivityMonitor"), "vacuity: the real monitor file")
        #expect(Self.monitorShapeFailures(source).isEmpty, "\(Self.monitorShapeFailures(source))")

        let mutants: [(String, String, String)] = [
            ("Wi-Fi only", "NWPathMonitor()", "NWPathMonitor(requiredInterfaceType: .wifi)"),
            ("prohibited types", "let fresh = NWPathMonitor()",
             "let fresh = NWPathMonitor(prohibitedInterfaceTypes: [.cellular])"),
            ("main-queue delivery", "fresh.start(queue: queue)", "fresh.start(queue: .main)"),
            ("stored, reused monitor", "    private let lock = NSLock()",
             "    private let shared = NWPathMonitor()\n    private let lock = NSLock()"),
            ("interface read", "let status = Self.status(for: path.status)",
             "let status = Self.status(for: path.status); _ = path.availableInterfaces"),
            ("stop no longer cancels", "        running.cancel()\n", "\n"),
        ]
        for (name, target, replacement) in mutants {
            let mutant = source.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != source, "canary setup '\(name)'")
            #expect(!Self.monitorShapeFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        let commented = source + "\n// never requiredInterfaceType: .wifi, never DispatchQueue.main\n"
        #expect(Self.monitorShapeFailures(commented).isEmpty, "a doc mention must not trip the lint")
    }

    // MARK: - Simulator isolation

    /// Banned in the simulator's code (comment-stripped, case-sensitive).
    static let simulatorBannedTokens = ["NWPath", "Network", "Dispatch", "Timer", "asyncAfter", "Logger", "logger",
                                        "ConnectivityLog", "URLSession", "Process", "Thread", "sleep", "socket",
                                        "PathConnectivityMonitor", "UserDefaults", "FileManager"]

    static func simulatorIsolationFailures(_ source: String) -> [String] {
        var failures: [String] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let words = trimmed.split(separator: " ")
            if let index = words.firstIndex(of: "import"), words[..<index].allSatisfy({ $0.hasPrefix("@") }) {
                failures.append("\(simulatorFile) must have zero imports, found: \(trimmed)")
            }
        }
        let code = LidGuardStructureTests.codeOnly(source)
        for token in simulatorBannedTokens where code.contains(token) {
            failures.append("'\(token)' in \(simulatorFile) — the simulator is in-memory only")
        }
        return failures
    }

    @Test func theSimulatorIsStructurallyIsolated() throws {
        let source = try Self.raw(Self.simulatorFile)
        try #require(source.contains("final class ConnectivitySimulator"), "vacuity: the simulator file")
        #expect(Self.simulatorIsolationFailures(source).isEmpty, "\(Self.simulatorIsolationFailures(source))")

        let anchor = "final class ConnectivitySimulator: ConnectivityInterface {"
        try #require(source.contains(anchor))
        var mutants = Self.simulatorBannedTokens.map { ("token \($0)", anchor + "\n    let canary = \($0)") }
        mutants += [
            ("import", "import Foundation\n" + anchor),
            ("attributed import", "@preconcurrency import Dispatch\n" + anchor),
        ]
        for (name, replacement) in mutants {
            let mutant = source.replacingOccurrences(of: anchor, with: replacement)
            #expect(mutant != source, "canary setup '\(name)'")
            #expect(!Self.simulatorIsolationFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        let commented = source.replacingOccurrences(of: anchor, with: anchor + "\n    // never Network, Timer, Logger")
        #expect(Self.simulatorIsolationFailures(commented).isEmpty, "a doc mention must not trip the lint")
    }

    // MARK: - Seam count (startup protocol swap)

    /// The ONE construction site of each implementation is the startup swap
    /// in `ConnectivityWiring.makeInterface`, and its debug branch builds the
    /// simulator — so debugBattery mode can never hold a real path monitor.
    static let swapExpression = "debugBattery ? ConnectivitySimulator() : PathConnectivityMonitor()"

    static func seamFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for token in ["PathConnectivityMonitor(", "ConnectivitySimulator("] {
            let sites = sources.flatMap { source in
                Array(repeating: source.name, count: source.text.components(separatedBy: token).count - 1)
            }
            if sites != [interfaceFile] {
                failures.append("'\(token)' is constructed at \(sites) — expected exactly one site, in \(interfaceFile)")
            }
        }
        let interface = sources.first { $0.name == interfaceFile }?.text ?? ""
        if interface.components(separatedBy: swapExpression).count - 1 != 1 {
            failures.append("the startup swap must read exactly '\(swapExpression)'")
        }
        return failures
    }

    @Test func eachImplementationHasASingleConstructionSite() throws {
        let sources = try Self.sources()
        #expect(Self.seamFailures(sources).isEmpty, "\(Self.seamFailures(sources))")

        let canaries: [(String, [(name: String, text: String)])] = [
            ("app builds the real monitor", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet m = PathConnectivityMonitor()" }),
            ("controller builds a simulator", Self.mutate(sources, "FinishAlertController.swift") {
                $0 + "\nlet s = ConnectivitySimulator()" }),
            ("swapped branches", Self.mutate(sources, Self.interfaceFile) {
                $0.replacingOccurrences(of: Self.swapExpression,
                                        with: "debugBattery ? PathConnectivityMonitor() : ConnectivitySimulator()") }),
            ("real monitor in debug mode", Self.mutate(sources, Self.interfaceFile) {
                $0.replacingOccurrences(of: Self.swapExpression, with: "PathConnectivityMonitor()") }),
        ]
        for (name, mutant) in canaries {
            #expect(!Self.seamFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - Alert healing wiring (commit 3): the startup swap reaches the app

    /// The app's ONE connectivity source is the startup swap, called once, in
    /// NapCatApp, with the live debugBattery flag, straight into the finish
    /// alert's gated factory — so debugBattery mode can never observe the
    /// real path, and nothing else can build or hold another observer.
    static let appSwapCall = "connectivity: ConnectivityWiring.makeInterface(debugBattery: isDebugBattery)"

    static func startupWiringFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        let calls = sources.flatMap { source in
            Array(repeating: source.name,
                  count: source.text.components(separatedBy: "ConnectivityWiring.makeInterface(").count - 1)
        }
        if calls != ["NapCatApp.swift"] {
            failures.append("ConnectivityWiring.makeInterface( is called at \(calls) — expected once, in NapCatApp.swift")
        }
        let app = sources.first { $0.name == "NapCatApp.swift" }?.text ?? ""
        if app.components(separatedBy: appSwapCall).count - 1 != 1 {
            failures.append("NapCatApp must pass exactly '\(appSwapCall)'")
        }
        if let factory = app.range(of: "FinishAlertController.makeIfEnabled("),
           let swap = app.range(of: appSwapCall) {
            let call = app[factory.upperBound...]
            let end = call.range(of: "\n        )")?.lowerBound ?? call.endIndex
            if !(swap.lowerBound > factory.upperBound && swap.lowerBound < end) {
                failures.append("the swap must feed FinishAlertController.makeIfEnabled directly")
            }
        } else {
            failures.append("NapCatApp does not build the finish alert with the connectivity swap")
        }
        return failures
    }

    @Test func theStartupSwapFeedsTheFinishAlertOnce() throws {
        let sources = try Self.sources()
        #expect(Self.startupWiringFailures(sources).isEmpty, "\(Self.startupWiringFailures(sources))")
        let canaries: [(String, [(name: String, text: String)])] = [
            ("hard-wired real monitor", Self.mutate(sources, "NapCatApp.swift") {
                $0.replacingOccurrences(of: "makeInterface(debugBattery: isDebugBattery)",
                                        with: "makeInterface(debugBattery: false)") }),
            ("second swap call", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet c = ConnectivityWiring.makeInterface(debugBattery: false)" }),
            ("controller builds its own", Self.mutate(sources, "FinishAlertController.swift") {
                $0 + "\nlet c = ConnectivityWiring.makeInterface(debugBattery: false)" }),
            ("swap removed", Self.mutate(sources, "NapCatApp.swift") {
                $0.replacingOccurrences(of: Self.appSwapCall, with: "connectivity: someInterface") }),
        ]
        for (name, mutant) in canaries {
            #expect(!Self.startupWiringFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    /// Zero footprint by construction: the ONLY place the path is observed is
    /// the controller's `.startMonitor` effect (healing armed), and the only
    /// stop is its `.stopMonitor` effect — no other file starts a monitor.
    static func observationSiteFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for (token, arm) in [("connectivity.start", "case .startMonitor:"), ("connectivity.stop()", "case .stopMonitor:")] {
            let sites = sources.flatMap { source in
                Array(repeating: source.name, count: source.text.components(separatedBy: token).count - 1)
            }
            if sites != ["FinishAlertController.swift"] {
                failures.append("'\(token)' at \(sites) — expected exactly once, in FinishAlertController.swift")
                continue
            }
            let controller = sources.first { $0.name == "FinishAlertController.swift" }?.text ?? ""
            guard let effect = controller.range(of: arm), let call = controller.range(of: token),
                  call.lowerBound > effect.upperBound,
                  !controller[effect.upperBound..<call.lowerBound].contains("case .") else {
                failures.append("'\(token)' must run only in the healing '\(arm)' effect")
                continue
            }
        }
        return failures
    }

    @Test func thePathIsObservedOnlyWhileHealingIsArmed() throws {
        let sources = try Self.sources()
        #expect(Self.observationSiteFailures(sources).isEmpty, "\(Self.observationSiteFailures(sources))")
        let canaries: [(String, [(name: String, text: String)])] = [
            ("app starts the monitor", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc canary(_ connectivity: ConnectivityInterface) { connectivity.start { _ in } }" }),
            ("second start in the controller", Self.mutate(sources, "FinishAlertController.swift") {
                $0 + "\nfunc canary(_ connectivity: ConnectivityInterface) { connectivity.start { _ in } }" }),
            ("start outside the startMonitor effect", Self.mutate(sources, "FinishAlertController.swift") {
                $0.replacingOccurrences(of: "case .startMonitor:", with: "case .stopMonitor where false:")
            }),
            ("stop outside the stopMonitor effect", Self.mutate(sources, "FinishAlertController.swift") {
                $0.replacingOccurrences(of: "case .stopMonitor:", with: "case .flush where false:")
            }),
        ]
        for (name, mutant) in canaries {
            #expect(!Self.observationSiteFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    /// The lid lane is EXEMPT: no B2 file (lid policy, lid controller, the
    /// senders, the sleep source) names the path, the connectivity interface
    /// or the healing state — a lid alert is never gated, queued or flushed,
    /// and it never reads whether the Mac is offline.
    static let pathTokens = ["Connectivity", "connectivity", "AlertHealing", "healing", "Healing", "NWPath"]

    /// The one allowed mention: the sender's own URLSession setting that a
    /// publish NEVER waits for connectivity (the exemption, in config form).
    static let allowedSenderSetting = "configuration.waitsForConnectivity = false"

    static func lidLanePathFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for (name, raw) in sources where LidGuardStructureTests.b2Files.contains(name) {
            let text = raw.replacingOccurrences(of: allowedSenderSetting, with: "")
            for token in pathTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — the lid lane never reads the path or the healing state")
            }
        }
        if sources.filter({ LidGuardStructureTests.b2Files.contains($0.name) }).count
            != LidGuardStructureTests.b2Files.count {
            failures.append("a B2 file is missing — the lint would be vacuous")
        }
        return failures
    }

    @Test func theLidLaneNeverReadsThePath() throws {
        let sources = try Self.sources()
        #expect(Self.lidLanePathFailures(sources).isEmpty, "\(Self.lidLanePathFailures(sources))")
        // Vacuity: the miss counter the healing reads really lives there.
        let lid = try #require(sources.first { $0.name == "LidGuardController.swift" })
        #expect(lid.text.contains("var lidAlertMissCount: Int"))
        let sender = try #require(sources.first { $0.name == "NtfyMessageSender.swift" })
        #expect(sender.text.contains(Self.allowedSenderSetting), "the allow-listed setting must be real")
        // Flipping that setting (a publish parked until the network returns)
        // is caught too.
        #expect(!Self.lidLanePathFailures(Self.mutate(sources, "NtfyMessageSender.swift") {
            $0.replacingOccurrences(of: Self.allowedSenderSetting, with: "configuration.waitsForConnectivity = true")
        }).isEmpty, "canary 'publishes wait for connectivity' was NOT caught")
        let canaries: [(String, String, String)] = [
            ("lid gate reads the offline flag", "LidGuardController.swift", "\nlet c = finishAlert.connectivityOffline"),
            ("lid controller holds the interface", "LidGuardController.swift", "\nlet c: ConnectivityInterface? = nil"),
            ("sender reads the healing phase", "NtfyMessageSender.swift", "\nlet p = AlertHealingPhase.offline"),
            ("policy reads a path", "LidGuardPolicy.swift", "\nlet p: NWPath? = nil"),
        ]
        for (name, file, code) in canaries {
            #expect(!Self.lidLanePathFailures(Self.mutate(sources, file) { $0 + code }).isEmpty,
                    "canary '\(name)' was NOT caught")
        }
        // Comments may name the boundary (the sources are comment-stripped).
        #expect(Self.lidLanePathFailures(Self.mutate(sources, "LidGuardController.swift") {
            $0 + LidGuardStructureTests.codeOnly("\n// never reads connectivity or healing state")
        }).isEmpty)
    }

    // MARK: - Zero wakeups

    /// Nothing in the subsystem runs periodically or defers work: the real
    /// monitor only reacts to the system's path updates, and the owner's
    /// debounce lives in its own one-shot scheduler.
    static let schedulingTokens = ["Timer", "asyncAfter", "makeTimerSource", "repeating", "sleep(", "Task {",
                                   "Task.sleep", "DispatchSource"]

    static func schedulingFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for (name, text) in sources where connectivityFiles.contains(name) {
            for token in schedulingTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — the connectivity interface never schedules anything")
            }
        }
        if sources.filter({ connectivityFiles.contains($0.name) }).count != connectivityFiles.count {
            failures.append("a connectivity file is missing — the lint would be vacuous")
        }
        return failures
    }

    @Test func theConnectivityFilesNeverScheduleAnything() throws {
        let sources = try Self.sources()
        #expect(Self.schedulingFailures(sources).isEmpty, "\(Self.schedulingFailures(sources))")
        for file in Self.connectivityFiles {
            for token in ["let t = Timer.scheduledTimer", "DispatchQueue.main.asyncAfter(deadline: .now()) {}",
                          "let s = DispatchSource.makeTimerSource()"] {
                #expect(!Self.schedulingFailures(Self.mutate(sources, file) { $0 + "\n" + token }).isEmpty,
                        "canary '\(token)' in \(file) was NOT caught")
            }
        }
    }

    // MARK: - Log hygiene ("connectivity" category)

    /// `.public` interpolations allowed on a connectivity log line: fixed
    /// words only. Nothing is ever logged `.private` — there is nothing worth
    /// hiding to say.
    static let publicLogExpressions: Set<String> = ["status.rawValue"]

    /// A connectivity log line may never name these — the topic is a
    /// password, and network / interface names and addresses identify where
    /// the Mac is.
    static let logSecretTokens = ["topic", "Topic", "url", "URL", "endpoint", "destination", "server", "ssid",
                                  "SSID", "nterface", "debugDescription", "description", "address", "hostname",
                                  "\\(path", "sessionID"]

    static let connectivityLoggerDeclaration =
        #"private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "connectivity")"#

    static func logFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        // Exactly one file declares the category: the interface file.
        let declaring = sources.filter { $0.text.contains("category: \"connectivity\"") }.map(\.name)
        if declaring != [interfaceFile] {
            failures.append("the connectivity logger is declared in \(declaring) — expected only \(interfaceFile)")
        }
        for (name, text) in sources where connectivityFiles.contains(name) {
            failures += LidGuardStructureTests.logLintFailures(text, file: name)
            if name != interfaceFile {
                // The monitor and the simulator log only through ConnectivityLog.
                for call in LidGuardStructureTests.logCalls(in: text) {
                    failures.append("\(name):\(call.line): log call '\(call.text.prefix { $0 != "\n" })' — log through ConnectivityLog")
                }
                for token in ["Logger", "import os", "os_log"] where text.contains(token) {
                    failures.append("'\(token)' in \(name) — only \(interfaceFile) holds the connectivity logger")
                }
                continue
            }
            if !text.contains(connectivityLoggerDeclaration) {
                failures.append("\(interfaceFile) must declare the connectivity logger exactly as expected")
            }
            for unit in LidGuardStructureTests.logScanUnits(text) {
                for secret in logSecretTokens where unit.contains(secret) {
                    failures.append("\(name): a connectivity log line carries '\(secret)': \(unit)")
                }
                for body in FinishAlertStructureTests.interpolations(in: unit) {
                    guard let split = body.range(of: ", privacy: ", options: .backwards) else {
                        failures.append("\(name): interpolation without a privacy level: \(unit)")
                        continue
                    }
                    let expression = String(body[..<split.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let level = String(body[split.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if level != ".public" || !publicLogExpressions.contains(expression) {
                        failures.append("\(name): '\(expression)' at '\(level)' is not a fixed connectivity word: \(unit)")
                    }
                }
            }
            // Type-level: no ConnectivityLog entry point takes a String.
            if let start = text.range(of: "enum ConnectivityLog {") {
                let body = text[start.upperBound...]
                let declaration = body[..<(body.range(of: "\n}")?.lowerBound ?? body.endIndex)]
                if declaration.contains(": String") || declaration.contains("Substring") {
                    failures.append("a ConnectivityLog entry point takes text — fixed words only")
                }
            } else {
                failures.append("enum ConnectivityLog not found in \(interfaceFile)")
            }
        }
        return failures
    }

    @Test func connectivityLogLinesCarryFixedWordsOnly() throws {
        let sources = try Self.sources()
        #expect(Self.logFailures(sources).isEmpty, "\(Self.logFailures(sources))")
        // Vacuity: the facade really logs, and the monitor really uses it.
        let interface = try #require(sources.first { $0.name == Self.interfaceFile })
        #expect(LidGuardStructureTests.logCalls(in: interface.text).count >= 3)
        let monitor = try #require(sources.first { $0.name == Self.monitorFile })
        #expect(monitor.text.contains("ConnectivityLog.pathChanged(status)"))

        let anchor = "enum ConnectivityLog {"
        let interfaceMutants: [(String, String)] = [
            ("text parameter",
             "    static func leak(_ name: String) { logger.notice(\"connectivity: \\(name, privacy: .public)\") }"),
            ("interface name at private",
             "    static func leak(_ s: ConnectivityPathStatus) { logger.notice(\"connectivity: \\(s.debugDescription, privacy: .private)\") }"),
            ("network name", "    static func leak() { logger.notice(\"connectivity: joined ssid\") }"),
            ("unannotated", "    static func leak(_ n: Int) { logger.notice(\"connectivity: \\(n)\") }"),
            ("unlisted public", "    static func leak(_ n: Int) { logger.notice(\"connectivity: \\(n, privacy: .public)\") }"),
            ("second logger", "    private static let other = Logger(subsystem: \"x\", category: \"y\")"),
            ("split call", "    static func leak() { logger.notice(\n        \"connectivity\") }"),
        ]
        for (name, line) in interfaceMutants {
            let mutant = Self.mutate(sources, Self.interfaceFile) { $0.replacingOccurrences(of: anchor, with: anchor + "\n" + line) }
            #expect(!Self.logFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        let shellMutants: [(String, String, String)] = [
            ("monitor logs directly", Self.monitorFile, "\nfunc canary() { Self.logger.notice(\"x\") }"),
            ("monitor declares a logger", Self.monitorFile,
             "\n" + Self.connectivityLoggerDeclaration.replacingOccurrences(of: "connectivity", with: "path")),
            ("simulator prints", Self.simulatorFile, "\nfunc canary() { print(\"x\") }"),
            ("second category owner", "NapCatApp.swift",
             "\nlet x = Logger(subsystem: \"com.muratalkan.napcat\", category: \"connectivity\")"),
        ]
        for (name, file, code) in shellMutants {
            #expect(!Self.logFailures(Self.mutate(sources, file) { $0 + code }).isEmpty, "canary '\(name)' was NOT caught")
        }
    }
}
