// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat
import NapCatWire

/// Lints the COMMITTED Resources/NapCat.entitlements (located from this
/// file's path). `make` applies it only when signing with a real identity
/// (`ENTITLEMENTS=Resources/NapCat.entitlements`, the release workflow's
/// Developer ID build); ad-hoc builds never carry it, because AMFI kills an
/// ad-hoc binary that claims restricted entitlements. The plist must grant
/// exactly what the runtime probe looks for, under this bundle's own App ID,
/// in the one CloudKit environment a Developer ID profile provisions — the
/// key set the F3 spike proved with a Developer ID profile (2026-11-20).
struct ReleaseEntitlementsTests {
    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)  // Tests/NapCatTests/<this file>
            .deletingLastPathComponent() // NapCatTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    private static func plist(_ relativePath: String) throws -> [String: Any] {
        let data = try Data(contentsOf: repoRoot.appendingPathComponent(relativePath))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private static func entitlements() throws -> [String: Any] {
        try plist("Resources/NapCat.entitlements")
    }

    /// A bundle signed with this plist lights up the CloudKit transport: the
    /// pure decision behind `CloudKitEntitlementProbe.isEntitled` accepts the
    /// committed values of the two keys it reads.
    @Test func theCommittedEntitlementsSatisfyTheRuntimeProbe() throws {
        let entitlements = try Self.entitlements()
        #expect(CloudKitEntitlementProbe.grants(
            services: entitlements[CloudKitEntitlementProbe.servicesEntitlement],
            containers: entitlements[CloudKitEntitlementProbe.containersEntitlement]
        ), "Resources/NapCat.entitlements must grant the CloudKit service and \(AlertWire.containerIdentifier)")
    }

    /// The application identifier is TEAM.<CFBundleIdentifier> — the App ID
    /// the Developer ID profile is issued for. A bundle id change must move
    /// both files together, or the release run's profile check fails.
    @Test func theApplicationIdentifierIsThisBundlesOwn() throws {
        let entitlements = try Self.entitlements()
        let bundleID = try #require(try Self.plist("Resources/Info.plist")["CFBundleIdentifier"] as? String)
        let team = try #require(entitlements["com.apple.developer.team-identifier"] as? String)
        #expect(team.count == 10 && team.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) },
                "the team identifier is a 10-character Apple team ID")
        #expect(entitlements["com.apple.application-identifier"] as? String == "\(team).\(bundleID)")
    }

    /// Exactly the spike-proven keys and values: nothing else is claimed (an
    /// extra restricted key the profile does not grant makes AMFI refuse to
    /// launch the signed app), and the environment is Production — the only
    /// one a Developer ID profile provisions.
    @Test func exactlyTheSpikeProvenKeysAndValues() throws {
        let entitlements = try Self.entitlements()
        #expect(Set(entitlements.keys) == [
            "com.apple.application-identifier",
            "com.apple.developer.team-identifier",
            "com.apple.developer.icloud-services",
            "com.apple.developer.icloud-container-identifiers",
            "com.apple.developer.icloud-container-environment",
        ])
        #expect(entitlements["com.apple.developer.icloud-services"] as? [String] == ["CloudKit"])
        #expect(entitlements["com.apple.developer.icloud-container-identifiers"] as? [String]
                == [AlertWire.containerIdentifier])
        #expect(entitlements["com.apple.developer.icloud-container-environment"] as? String == "Production")
    }

    /// A plain `make` stays unentitled: both variables default to empty, the
    /// ad-hoc command is still exactly `codesign --force -s -`, and inside the
    /// ad-hoc branch either variable stops make with an error. With a real
    /// identity the profile is embedded BEFORE the bundle is signed (codesign
    /// seals it), and codesign gets --entitlements only when one is given.
    @Test func aPlainMakeStaysUnentitledAndAdHocRefusesEntitlements() throws {
        let makefile = try String(contentsOf: Self.repoRoot.appendingPathComponent("Makefile"), encoding: .utf8)
        let lines = makefile.components(separatedBy: "\n")
        func index(_ line: String) -> Int? { lines.firstIndex(of: line) }

        let order = [
            "ENTITLEMENTS ?=",
            "PROVISIONING_PROFILE ?=",
            "ifeq ($(strip $(SIGN_IDENTITY)),-)",
            "CODESIGN := codesign --force -s -",
            "ifneq ($(strip $(ENTITLEMENTS)$(PROVISIONING_PROFILE)),)",
        ].map(index)
        #expect(!order.contains(nil), "Makefile lines missing: \(order)")
        let found = order.compactMap { $0 }
        #expect(found == found.sorted() && Set(found).count == found.count,
                "the defaults, then the ad-hoc branch, then its guard — in that order")
        if let guardLine = found.last {
            #expect(lines[guardLine + 1].hasPrefix("$(error ENTITLEMENTS and PROVISIONING_PROFILE need a real SIGN_IDENTITY"))
            #expect(lines[guardLine + 2] == "endif" && lines[guardLine + 3] == "else",
                    "the guard must sit inside the ad-hoc branch only")
        }

        let embed = "\t$(if $(strip $(PROVISIONING_PROFILE)),install -m 0644 \"$(strip $(PROVISIONING_PROFILE))\" "
            + "$(APP)/Contents/embedded.provisionprofile)"
        let sign = "\t$(CODESIGN)$(if $(strip $(ENTITLEMENTS)), --entitlements \"$(strip $(ENTITLEMENTS))\") $(APP)"
        let embedAt = try #require(index(embed), "the profile is embedded as Contents/embedded.provisionprofile")
        let signAt = try #require(index(sign), "codesign gets --entitlements only when ENTITLEMENTS is set")
        #expect(signAt == embedAt + 1, "embed the profile immediately before signing")
        let assignments = lines.filter { $0.hasPrefix("ENTITLEMENTS") || $0.hasPrefix("PROVISIONING_PROFILE") }
        #expect(assignments == ["ENTITLEMENTS ?=", "PROVISIONING_PROFILE ?="],
                "both variables are assigned once, empty — a plain `make` never entitles")
    }

    /// Every violation: only the app's own signing line names the
    /// entitlements; the two nested helpers (the channel server and the
    /// reply link helper) are signed with neither entitlements nor a
    /// profile, by their identifiers alone.
    static func nestedSigningFailures(_ makefile: String) -> [String] {
        let signing = makefile.components(separatedBy: "\n").filter { $0.contains("$(CODESIGN)") }
        let app = "\t$(CODESIGN)$(if $(strip $(ENTITLEMENTS)), --entitlements \"$(strip $(ENTITLEMENTS))\") $(APP)"
        let helpers = [
            "\t$(CODESIGN) --identifier $(CHANNEL_IDENTIFIER) $(APP)/Contents/MacOS/$(CHANNEL)",
            "\t$(CODESIGN) --identifier $(LINK_IDENTIFIER) $(APP)/Contents/MacOS/$(LINK)",
        ]
        var failures: [String] = []
        if signing != helpers + [app] { failures.append("the signing lines are the two helpers', then the app's: \(signing)") }
        for line in signing where line != app {
            for word in ["ENTITLEMENTS", "--entitlements", "PROVISIONING_PROFILE", "embedded.provisionprofile"] where line.contains(word) {
                failures.append("a helper's signing line names \(word): \(line)")
            }
        }
        return failures
    }

    /// Every violation: each line of the build that puts one of the reply
    /// plugin's files into the bundle comes before the first signing line,
    /// so the app's signature covers the files, and no signing line names
    /// them: they are no code and take no entitlements.
    static func pluginSealingFailures(_ makefile: String) -> [String] {
        let recipe = makefile.components(separatedBy: "\n").filter { $0.hasPrefix("\t") }
        let placed = recipe.indices.filter { recipe[$0].contains("$(PLUGIN_COPY)") }
        let signed = recipe.indices.filter { recipe[$0].contains("$(CODESIGN)") }
        guard let last = placed.last, let first = signed.first else { return ["the plugin is bundled and the app is signed"] }
        var failures: [String] = []
        if last > first { failures.append("a plugin file is written after something was signed: \(recipe[last])") }
        if !Set(placed).isDisjoint(with: signed) { failures.append("a signing line names the plugin's files") }
        return failures
    }

    /// The reply plugin's files are sealed by the app's own signature.
    @Test func theReplyPluginIsInPlaceBeforeAnythingIsSigned() throws {
        let makefile = try String(contentsOf: Self.repoRoot.appendingPathComponent("Makefile"), encoding: .utf8)
        #expect(Self.pluginSealingFailures(makefile).isEmpty, "\(Self.pluginSealingFailures(makefile))")
        let app = "\t$(CODESIGN)$(if $(strip $(ENTITLEMENTS)), --entitlements \"$(strip $(ENTITLEMENTS))\") $(APP)\n"
        let copy = "\tinstall -m 0644 $(PLUGIN_SOURCE)/plugins/napcat/hooks/register.js $(PLUGIN_COPY)/plugins/napcat/hooks/register.js\n"
        let mutants: [(String, String)] = [
            ("copied after the signing", makefile.replacingOccurrences(of: copy, with: "").replacingOccurrences(of: app, with: app + copy)),
            ("signed by itself", makefile.replacingOccurrences(of: app, with: "\t$(CODESIGN) $(PLUGIN_COPY)\n" + app)),
            ("not bundled", makefile.replacingOccurrences(of: "$(PLUGIN_COPY)", with: "dist/claude")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != makefile, "canary setup '\(name)': target text must exist")
            #expect(!Self.pluginSealingFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }

    /// The reply link helper is signed like the channel server: never with
    /// entitlements, whatever `make` is given.
    @Test func theNestedHelpersAreNeverSignedWithEntitlements() throws {
        let makefile = try String(contentsOf: Self.repoRoot.appendingPathComponent("Makefile"), encoding: .utf8)
        #expect(Self.nestedSigningFailures(makefile).isEmpty, "\(Self.nestedSigningFailures(makefile))")
        let link = "\t$(CODESIGN) --identifier $(LINK_IDENTIFIER) $(APP)/Contents/MacOS/$(LINK)"
        let mutants: [(String, String)] = [
            ("the link helper entitled", makefile.replacingOccurrences(
                of: link, with: "\t$(CODESIGN)$(if $(strip $(ENTITLEMENTS)), --entitlements \"$(strip $(ENTITLEMENTS))\") --identifier $(LINK_IDENTIFIER) $(APP)/Contents/MacOS/$(LINK)")),
            ("the link helper unsigned", makefile.replacingOccurrences(of: link + "\n", with: "")),
            ("the link helper re-signed with the app", makefile.replacingOccurrences(of: link + "\n", with: "") + "\n" + link + "\n"),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != makefile, "canary setup '\(name)': target text must exist")
            #expect(!Self.nestedSigningFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }
}
