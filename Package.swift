// swift-tools-version:6.0
import Foundation
import PackageDescription

// With Command Line Tools only (no Xcode.app), SwiftPM passes the toolchain's
// Developer/Frameworks directory as an import path (-I) instead of a framework
// search path (-F), so `import Testing` fails to resolve. Add the -F path
// explicitly when that directory exists; on machines with full Xcode the
// directory is absent and no flags are added. Test target only — the release
// binary is unaffected. See PLAN.md decision log 2026-07-09.
let cltFrameworksPath = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let hasCLTFrameworks = FileManager.default.fileExists(atPath: cltFrameworksPath)

let testSwiftSettings: [SwiftSetting] = hasCLTFrameworks
    ? [.unsafeFlags(["-F", cltFrameworksPath])]
    : []
let testLinkerSettings: [LinkerSetting] = hasCLTFrameworks
    ? [.unsafeFlags(["-F", cltFrameworksPath, "-Xlinker", "-rpath", "-Xlinker", cltFrameworksPath])]
    : []

let package = Package(
    name: "NapCat",
    // The iOS entry only states a floor for consumers of `NapCatWire` (the
    // NapCat Phone receiver, F3); it has no effect on the macOS build.
    platforms: [
        .macOS(.v14),
        .iOS(.v18),
    ],
    products: [
        // The shared wire contract (CloudKit container, record types, field
        // keys, subscription IDs) and the pure F4 approval core (the gate
        // tables, the prompt lifecycle, the channel server's two wires) — the
        // one source of truth both apps import.
        .library(name: "NapCatWire", targets: ["NapCatWire"]),
        // F4: the channel server Claude Code spawns for a wired session
        // (slice S1). `make` bundles it as Contents/MacOS/napcat-channel.
        .executable(name: "napcat-channel", targets: ["NapCatChannel"]),
        // F4 replies: the reply link's helper. `make` bundles it as
        // Contents/MacOS/napcat-link; nothing in the app starts it.
        .executable(name: "napcat-link", targets: ["NapCatLinkTool"]),
    ],
    targets: [
        // Constants and pure logic only: zero imports, no I/O — so it builds
        // for iOS too (WireContractTests locks both).
        .target(
            name: "NapCatWire"
        ),
        .executableTarget(
            name: "NapCat",
            dependencies: ["NapCatSeam", "NapCatWire"]
        ),
        // Remote approvals: the same-user Unix-socket seam between the channel
        // server and the app. macOS only, never linked by the phone app.
        .target(
            name: "NapCatSeam",
            dependencies: ["NapCatWire"]
        ),
        // macOS only, never linked by the phone app.
        .executableTarget(
            name: "NapCatChannel",
            dependencies: ["NapCatSeam", "NapCatWire"]
        ),
        // F4 replies: the reply link helper's logic, tested at injected
        // paths. macOS only, never linked by the phone app.
        .target(
            name: "NapCatLink",
            dependencies: ["NapCatSeam", "NapCatWire"]
        ),
        // The helper's `main` alone. No test target depends on it.
        .executableTarget(
            name: "NapCatLinkTool",
            dependencies: ["NapCatLink"]
        ),
        .testTarget(
            name: "NapCatTests",
            dependencies: ["NapCat", "NapCatChannel", "NapCatLink", "NapCatSeam", "NapCatWire"],
            swiftSettings: testSwiftSettings,
            linkerSettings: testLinkerSettings
        ),
    ]
)
