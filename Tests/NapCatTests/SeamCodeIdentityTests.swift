// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Security
import Testing
@testable import NapCatSeam

/// Marks this test bundle's own executable (ad hoc, as the linker signs it).
final class SeamCodeIdentityBundleMarker {}

/// #306: the seam's code check (`SeamCodeIdentity`). The requirement is
/// pinned to the text the install script checks and to the committed team;
/// the check runs with the real Security framework on this test process's
/// own audit token, which is not NapCat's Developer ID build, so each case
/// here is a refusal beside a control that shows the check itself works.
/// Accepting NapCat's own build needs its Developer ID signature, so it is
/// checked outside the suite. No keychain item, no network, no other
/// process.
struct SeamCodeIdentityTests {
    static let developerIDTail: String = " and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
        + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"HJSC985877\""

    /// This process's audit token, as a socket pair's peer token reads it.
    static func ownToken() throws -> audit_token_t {
        var pair: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer {
            close(pair[0])
            close(pair[1])
        }
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout<audit_token_t>.size)
        try #require(getsockopt(pair[0], SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0)
        return token
    }

    // MARK: - The requirement

    /// Exactly NapCat's Developer ID Application signature for its team,
    /// under each program's identifier: no term may go.
    @Test func theRequirementIsNapCatsDeveloperIDBuildUnderEachIdentifier() {
        #expect(SeamProgram.allCases == [.app, .channelServer])
        #expect(SeamProgram.app.identifier == "com.muratalkan.napcat")
        #expect(SeamProgram.channelServer.identifier == "com.muratalkan.napcat.channel")
        #expect(SeamCodeIdentity.team == "HJSC985877")
        let app: String = "identifier \"com.muratalkan.napcat\"" + Self.developerIDTail
        let channel: String = "identifier \"com.muratalkan.napcat.channel\"" + Self.developerIDTail
        #expect(SeamCodeIdentity.requirement(.app) == app)
        #expect(SeamCodeIdentity.requirement(.channelServer) == channel)
        #expect(SeamCodeIdentity.flags == [.noNetworkAccess], "no network: no online revocation or notarization lookup")
        #expect(SeamCodeIdentity.timeoutSeconds == 2)
    }

    /// Each requirement compiles, and Security reads back every term.
    @Test(arguments: SeamProgram.allCases)
    func theRequirementCompilesWithEveryTerm(_ program: SeamProgram) throws {
        var requirement: SecRequirement?
        let created: OSStatus = SecRequirementCreateWithString(SeamCodeIdentity.requirement(program) as CFString, [], &requirement)
        try #require(created == errSecSuccess)
        let compiled = try #require(requirement)
        var text: CFString?
        try #require(SecRequirementCopyString(compiled, [], &text) == errSecSuccess)
        let readBack: String = try #require(text) as String
        let terms: [String] = ["identifier \"" + program.identifier + "\"", "anchor apple generic", "1.2.840.113635.100.6.2.6",
                               "1.2.840.113635.100.6.1.13", "leaf[subject.OU] = HJSC985877"]
        for term in terms {
            #expect(readBack.contains(term), "'\(term)' in \(readBack)")
        }
    }

    // MARK: - One team and two identifiers, the installer's and the bundle's

    /// What the parity reads: the install script, the entitlements' team,
    /// the Info.plist's bundle identifier and the Makefile.
    struct Committed {
        let install: String
        let team: String
        let bundleIdentifier: String
        let makefile: String

        static func read() throws -> Committed {
            let entitlements = try PropertyListSerialization.propertyList(
                from: Data(try ChannelInstallStructureTests.read(ChannelInstallStructureTests.entitlementsPath).utf8), format: nil)
            let plist = try PropertyListSerialization.propertyList(
                from: Data(try ChannelInstallStructureTests.read(ChannelInstallStructureTests.infoPlistPath).utf8), format: nil)
            let team = try #require((entitlements as? [String: Any])?["com.apple.developer.team-identifier"] as? String)
            let bundle = try #require((plist as? [String: Any])?["CFBundleIdentifier"] as? String)
            return Committed(install: try ChannelInstallStructureTests.read(ChannelInstallStructureTests.installPath), team: team,
                             bundleIdentifier: bundle, makefile: try ChannelInstallStructureTests.read(ChannelInstallStructureTests.makefilePath))
        }
    }

    /// The one value a script line `prefix…suffix` defines, or nil.
    static func defined(_ prefix: String, _ suffix: String, in text: String) -> String? {
        let lines: [String] = ChannelInstallStructureTests.lines(text).filter { $0.hasPrefix(prefix) && $0.hasSuffix(suffix) }
        guard lines.count == 1, let line = lines.first, line.count >= prefix.count + suffix.count else { return nil }
        return String(line.dropFirst(prefix.count).dropLast(suffix.count))
    }

    /// Every way the compiled-in check can drift from what the installer
    /// checks and the release is signed for.
    static func parityFailures(_ committed: Committed, team: String, requirement: (SeamProgram) -> String,
                               identifier: (SeamProgram) -> String) -> [String] {
        var failures: [String] = []
        if team != committed.team { failures.append("the compiled-in team \(team) is not the entitlements' \(committed.team)") }
        let scriptTeam: String? = defined("TEAM_IDENTIFIER=\"", "\"", in: committed.install)
        if scriptTeam != team { failures.append("the install script's team \(scriptTeam ?? "none") is not \(team)") }
        let scriptRequirement: String? = defined("TEAM_REQUIREMENT=\"", "\"", in: committed.install)
            .map { $0.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "$TEAM_IDENTIFIER", with: scriptTeam ?? "") }
        let named: [(SeamProgram, String?)] = [
            (.app, defined("BUNDLE_IDENTIFIER=\"", "\"", in: committed.install)),
            (.channelServer, defined("CHANNEL_IDENTIFIER=\"", "\"", in: committed.install)),
        ]
        for (program, scriptIdentifier) in named {
            if identifier(program) != scriptIdentifier {
                failures.append("\(program)'s identifier \(identifier(program)) is not the install script's \(scriptIdentifier ?? "none")")
            }
            let expected: String = "identifier \"" + identifier(program) + "\" and " + (scriptRequirement ?? "")
            if scriptRequirement == nil || requirement(program) != expected {
                failures.append("\(program)'s requirement is not the install script's: \(requirement(program))")
            }
        }
        if identifier(.app) != committed.bundleIdentifier {
            failures.append("the app's identifier is not the Info.plist's \(committed.bundleIdentifier)")
        }
        let makefileChannel: String? = defined("CHANNEL_IDENTIFIER := ", "", in: committed.makefile)
        if identifier(.channelServer) != makefileChannel {
            failures.append("the channel server's identifier is not the Makefile's \(makefileChannel ?? "none")")
        }
        return failures
    }

    /// The team is a constant of the binary, the same as the committed
    /// entitlements' and the install script's; each requirement is the
    /// install script's, word for word, under the identifier the script,
    /// the Info.plist and the Makefile name. Canaries: a drift on any side.
    @Test func theCheckIsTheInstallersUnderTheCommittedTeam() throws {
        let committed = try Committed.read()
        let failures: [String] = Self.parityFailures(committed, team: SeamCodeIdentity.team, requirement: SeamCodeIdentity.requirement,
                                                     identifier: { $0.identifier })
        #expect(failures.isEmpty, "\(failures)")
        let drifted: String = "ABCDE12345"
        let swapped: (SeamProgram) -> String = { $0 == .app ? SeamProgram.channelServer.identifier : SeamProgram.app.identifier }
        let mutants: [(String, [String])] = [
            ("the compiled-in team drifted", Self.parityFailures(committed, team: drifted, requirement: SeamCodeIdentity.requirement,
                                                                  identifier: { $0.identifier })),
            ("the entitlements' team drifted", Self.parityFailures(
                Committed(install: committed.install, team: drifted, bundleIdentifier: committed.bundleIdentifier, makefile: committed.makefile),
                team: SeamCodeIdentity.team, requirement: SeamCodeIdentity.requirement, identifier: { $0.identifier })),
            ("the script's team drifted", Self.parityFailures(
                Committed(install: committed.install.replacingOccurrences(of: "TEAM_IDENTIFIER=\"HJSC985877\"", with: "TEAM_IDENTIFIER=\"\(drifted)\""),
                          team: committed.team, bundleIdentifier: committed.bundleIdentifier, makefile: committed.makefile),
                team: SeamCodeIdentity.team, requirement: SeamCodeIdentity.requirement, identifier: { $0.identifier })),
            ("a requirement without its team term", Self.parityFailures(committed, team: SeamCodeIdentity.team, requirement: {
                SeamCodeIdentity.requirement($0).replacingOccurrences(of: " and certificate leaf[subject.OU] = \"HJSC985877\"", with: "") },
                identifier: { $0.identifier })),
            ("a requirement without its leaf term", Self.parityFailures(committed, team: SeamCodeIdentity.team, requirement: {
                SeamCodeIdentity.requirement($0).replacingOccurrences(of: " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists", with: "") },
                identifier: { $0.identifier })),
            ("a requirement without its identifier term", Self.parityFailures(committed, team: SeamCodeIdentity.team, requirement: {
                SeamCodeIdentity.requirement($0).replacingOccurrences(of: "identifier \"" + $0.identifier + "\" and ", with: "") },
                identifier: { $0.identifier })),
            ("the identifiers swapped", Self.parityFailures(committed, team: SeamCodeIdentity.team, requirement: SeamCodeIdentity.requirement,
                                                            identifier: swapped)),
            ("the script's requirement drifted", Self.parityFailures(
                Committed(install: committed.install.replacingOccurrences(of: "\"anchor apple generic and ", with: "\"anchor apple and "),
                          team: committed.team, bundleIdentifier: committed.bundleIdentifier, makefile: committed.makefile),
                team: SeamCodeIdentity.team, requirement: SeamCodeIdentity.requirement, identifier: { $0.identifier })),
        ]
        for (name, caught) in mutants {
            #expect(!caught.isEmpty, "canary '\(name)' must fail the parity")
        }
    }

    // MARK: - The check, on this process (the production road, refused)

    /// The production check looks this process up by its own audit token
    /// and finds it (so the refusals below are the requirement's, not a
    /// lookup that never works), and refuses it as either program: a test
    /// runner is not NapCat's Developer ID build. A requirement every valid
    /// running code meets passes on the same code.
    @Test func theCheckFindsThisProcessByItsTokenAndRefusesIt() throws {
        let token: audit_token_t = try Self.ownToken()
        let code: SecCode = try #require(SeamCodeIdentity.code(of: token), "the audit token names this running process")
        for program in SeamProgram.allCases {
            #expect(!SeamCodeIdentity.satisfies(code, SeamCodeIdentity.requirement(program)), "\(program)")
        }
        #expect(SeamCodeIdentity.satisfies(code, "always"), "control: the check passes valid running code a requirement admits")
        #expect(SeamCodeIdentity.judge(token) == nil)
        #expect(SeamCodeIdentity.program(of: token) == nil)
    }

    /// A token that names no running process (its ID version moved on, as it
    /// does when a process runs another program, or nothing but a process
    /// ID) finds no code: refused, never looked up some other way.
    @Test func aTokenThatNamesNoRunningProcessFindsNothing() throws {
        let token: audit_token_t = try Self.ownToken()
        var moved: audit_token_t = token
        moved.val.7 &+= 1
        var pidOnly = audit_token_t()
        pidOnly.val.5 = token.val.5
        for stale in [moved, pidOnly, audit_token_t()] {
            #expect(SeamCodeIdentity.code(of: stale) == nil)
            #expect(SeamCodeIdentity.judge(stale) == nil)
        }
    }

    /// A requirement that does not compile is a refusal, never a pass.
    @Test func aRequirementThatDoesNotCompileIsARefusal() throws {
        let code: SecCode = try #require(SeamCodeIdentity.code(of: try Self.ownToken()))
        for text in ["identifier \"x\" and (", "", "anchor apple generic and certificate leaf[subject.OU] ="] {
            #expect(!SeamCodeIdentity.satisfies(code, text), "'\(text)'")
        }
    }

    /// A check not done within its deadline is a refusal; one that is done
    /// gives its answer.
    @Test func aSlowCheckIsRefusedAtItsDeadline() {
        let start: UInt64 = DispatchTime.now().uptimeNanoseconds
        let slow: SeamProgram? = SeamCodeIdentity.bounded(0.05) {
            usleep(500_000)
            return .channelServer
        }
        let waited: UInt64 = DispatchTime.now().uptimeNanoseconds - start
        #expect(slow == nil)
        #expect(waited < 450_000_000, "the end waits for the deadline, not for the check")
        #expect(SeamCodeIdentity.bounded(2) { .channelServer } == .channelServer)
        #expect(SeamCodeIdentity.bounded(2) { .app } == .app)
        #expect(SeamCodeIdentity.bounded(2) { nil } == nil)
    }

    // MARK: - Other kinds of signature, judged by the same requirement

    /// The requirement judged against two real signatures that are not
    /// NapCat's Developer ID one, each beside a control the same signature
    /// meets: Apple's own (a system command, which `anchor apple` admits) and
    /// an ad-hoc one (this test bundle's executable, as the linker signs it).
    @Test func otherSignaturesAreRefusedByTheRequirement() throws {
        let marker: URL? = Bundle(for: SeamCodeIdentityBundleMarker.self).executableURL
        let adHoc: URL = try #require(marker)
        let rows: [(name: String, url: URL, control: String)] = [
            ("Apple's own signature", URL(fileURLWithPath: "/usr/bin/true"), "anchor apple"),
            ("an ad-hoc signature", adHoc, "always"),
        ]
        for row in rows {
            var created: SecStaticCode?
            try #require(SecStaticCodeCreateWithPath(row.url as CFURL, [], &created) == errSecSuccess, "\(row.name)")
            let code: SecStaticCode = try #require(created)
            #expect(Self.staticStatus(code, row.control) == errSecSuccess, "control for \(row.name)")
            for program in SeamProgram.allCases {
                #expect(Self.staticStatus(code, SeamCodeIdentity.requirement(program)) == errSecCSReqFailed, "\(row.name) as \(program)")
            }
        }
    }

    static func staticStatus(_ code: SecStaticCode, _ text: String) -> OSStatus {
        var requirement: SecRequirement?
        let created: OSStatus = SecRequirementCreateWithString(text as CFString, [], &requirement)
        guard created == errSecSuccess, let requirement else { return created }
        return SecStaticCodeCheckValidity(code, SeamCodeIdentity.flags, requirement)
    }
}
