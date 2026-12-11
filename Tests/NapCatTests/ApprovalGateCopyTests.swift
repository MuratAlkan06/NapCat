// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// F4: the copy of a prompt's preview that may go to the iPhone is built
/// once, by the gate, while it classifies the prompt. The gate hands back
/// the copy it built and checked (read by the floor's last pass right
/// before its one forward), the intake keeps exactly that copy and builds
/// none of its own, and a prompt for which the gate hands back no copy is
/// kept on the Mac (fail-closed). Fixtures are synthetic: made-up topics,
/// no real home folder.
struct ApprovalGateCopyTests {
    typealias Input = ApprovalGateOracleTests.Input
    typealias Sources = ApprovalChannelStructureTests.Sources

    /// What the caller's variable holds before the gate is asked: the gate
    /// clears it, so a kept prompt never carries it on.
    static let stale = #"{"command":"git status"}"#
    /// A made-up alert topic.
    static let topic = "Zq9xW2pL"

    /// The gate's answer and the copy it hands back, for one prompt.
    static func checked(_ input: Input, _ policy: ApprovalForwardingSet = .listedOnly,
                        topic: ApprovalFloorTopic? = nil) -> (answer: ApprovalClassification, copy: String?) {
        var copy: String? = stale
        let floorTopic: ApprovalFloorTopic = topic ?? ApprovalGateOracleTests.floorTopic(input)
        let answer: ApprovalClassification = ApprovalGate.classify(toolName: input.tool, inputPreview: input.preview, copy: &copy,
                                                                   topic: floorTopic, policy: policy)
        return (answer, copy)
    }

    /// The failures of one prompt under one set: the gate's answer is
    /// `classify`'s; it hands back a copy exactly when it forwards; and that
    /// copy is its own copy of the preview (`forwardedPreview`), in which the
    /// floor finds nothing.
    static func handBackFailures(_ input: Input, _ policy: ApprovalForwardingSet) -> (failures: [String], forwards: Bool) {
        let topic: ApprovalFloorTopic = ApprovalGateOracleTests.floorTopic(input)
        let plain: ApprovalClassification = ApprovalGate.classify(toolName: input.tool, inputPreview: input.preview, topic: topic,
                                                                  policy: policy)
        let (answer, copy) = checked(input, policy)
        var failures: [String] = []
        if answer != plain { failures.append("\(input.note): the answer changed, \(plain) to \(answer)") }
        let forwards: Bool = answer.forwardedTool != nil
        if forwards != (copy != nil) { failures.append("\(input.note): \(answer) with a copy: \(copy != nil)") }
        if forwards, let copy {
            let built: String? = ApprovalGate.forwardedPreview(toolName: input.tool, inputPreview: input.preview)
            if copy != built { failures.append("\(input.note): the copy handed back is not the gate's own copy") }
            let floor: ApprovalFloorOutcome = ApprovalGateOracleTests.floorOnCopy(tool: input.tool, copy: copy, topic: topic)
            if floor != .noMatch { failures.append("\(input.note): the floor finds \(floor) in the copy handed back") }
        }
        return (failures, forwards)
    }

    // MARK: - The gate hands back the copy it checked, with its forward alone

    /// On every catalogue row, floor spelling and captured prompt, under
    /// each of the nine effective sets, and on the corpus's first thousand
    /// under the listed commands alone: the answer is `classify`'s, a copy
    /// comes back exactly with a forward, and it is the gate's own copy, in
    /// which the floor finds nothing.
    @Test func theGateHandsBackItsCopyWithItsForwardAlone() {
        let inputs: [Input] = ApprovalGateOracleTests.catalogueInputs + ApprovalGateOracleTests.floorInputs
            + ApprovalGateOracleTests.captureInputs
        let sets: [(name: String, set: ApprovalForwardingSet)] = ApprovalGateOracleTests.nineSets
        #expect(sets.count == 9, "vacuity: the nine sets")
        var failures: [String] = []
        var forwarded = 0
        var kept = 0
        for (_, set) in sets {
            for input in inputs {
                let judged = Self.handBackFailures(input, set)
                failures += judged.failures
                if judged.forwards { forwarded += 1 } else { kept += 1 }
            }
        }
        for index in 0..<1_000 {
            failures += Self.handBackFailures(ApprovalGateOracleTests.corpusInput(index), .listedOnly).failures
        }
        #expect(failures.isEmpty, "\(failures.prefix(10))")
        #expect(forwarded > 0 && kept > 0, "vacuity: \(forwarded) forwarded, \(kept) kept")
    }

    /// A listed command with the members the copy leaves out or keeps: the
    /// copy handed back is the members the row checks, re-serialized
    /// without the description, never the relayed text.
    static let described: [String] = [
        #"{"command":"git status","description":"Show the working tree"}"#,
        #"{"description":"Show the changes","command":"git diff"}"#,
        #"{"command":"swift test","timeout":120000,"description":"Run the tests"}"#,
        #"{"command":"make test","timeout":5000}"#,
    ]

    @Test func theCopyHandedBackIsTheGatesOwnNeverTheRelayedText() throws {
        for preview in Self.described {
            let input = Input(tool: "Bash", preview: preview, topic: nil, note: preview)
            let (answer, copy) = Self.checked(input)
            #expect(answer == .forward(.bash), "\(preview)")
            let handed: String = try #require(copy, "\(preview)")
            #expect(handed == ApprovalGate.forwardedPreview(toolName: "Bash", inputPreview: preview), "\(preview)")
            #expect(!handed.contains("description"), "\(preview)")
            #expect(!preview.contains("description") || handed != preview, "\(preview)")
        }
    }

    // MARK: - A kept prompt gets no copy

    /// Prompts the gate keeps, one per reason, each with the code it is
    /// kept with and whether the gate's copy builder alone would have made
    /// a copy of it (so a copy handed back would be one of a kept prompt).
    static let keptCases: [(note: String, input: Input, topic: ApprovalFloorTopic, kept: ApprovalSuppression, buildable: Bool)] = [
        ("the floor: the topic in a listed command's description",
         Input(tool: "Bash", preview: #"{"command":"git status","description":"Look up "# + topic + #" first"}"#, topic: topic),
         .value(Array(topic.utf8)), .floor(.alertTopic), true),
        ("the floor: the topic cannot be read",
         Input(tool: "Bash", preview: #"{"command":"git status"}"#, topic: nil), .unreadable, .floorUnreadable(.topic), true),
        ("the policy: a command the listed commands do not hold",
         Input(tool: "Bash", preview: #"{"command":"ls -la"}"#, topic: nil), .absent, .unclassifiable(.commandNotInTable), true),
        ("the policy: a run in the background",
         Input(tool: "Bash", preview: #"{"command":"git status","run_in_background":true}"#, topic: nil), .absent,
         .unclassifiable(.argumentValue), true),
        ("a family: an unsandboxed run",
         Input(tool: "Bash", preview: #"{"command":"git status","dangerouslyDisableSandbox":true}"#, topic: nil), .absent,
         .forbidden(.privilegeEscalation), true),
        ("unclassifiable: not one strict object",
         Input(tool: "Bash", preview: #"{"command":"git status""#, topic: nil), .absent, .unclassifiable(.previewNotStrictJSON), false),
        ("unclassifiable: an unknown tool",
         Input(tool: "Glob", preview: #"{"pattern":"*.swift"}"#, topic: nil), .absent, .unclassifiable(.unknownTool), false),
        ("local-only: a Read",
         Input(tool: "Read", preview: #"{"file_path":"/Users/someone/project/README.md"}"#, topic: nil), .absent, .localOnlyRead, false),
        ("local-only: a Write",
         Input(tool: "Write", preview: #"{"file_path":"/Users/someone/project/a.txt","content":"x"}"#, topic: nil), .absent,
         .localOnlyFileEdit, false),
        ("local-only: an MCP tool",
         Input(tool: "mcp__notes__save", preview: #"{"text":"x"}"#, topic: nil), .absent, .localOnlyMCP, false),
    ]

    @Test func aPromptTheGateKeepsGetsNoCopy() {
        var buildable = 0
        for row in Self.keptCases {
            let (answer, copy) = Self.checked(row.input, topic: row.topic)
            #expect(answer == .suppress(row.kept), "\(row.note): \(answer)")
            #expect(copy == nil, "\(row.note): a copy came back")
            let built: String? = ApprovalGate.forwardedPreview(toolName: row.input.tool, inputPreview: row.input.preview)
            #expect((built != nil) == row.buildable, "\(row.note): the builder alone")
            if built != nil { buildable += 1 }
        }
        #expect(buildable >= 4, "vacuity: kept prompts the builder alone would copy")
    }

    // MARK: - The intake keeps the gate's copy

    /// Armed: each listed command reaches the record store with exactly the
    /// copy the gate handed back for it, never the relayed text.
    @Test func theIntakeSavesTheCopyTheGateHandedBack() throws {
        let harness = IntakeHarness()
        let requests: [String] = IntakeHarness.requestIDs(Self.described.count)
        for (request, preview) in zip(requests, Self.described) {
            harness.receive(request, preview: preview)
            let saved = try #require(harness.sink.saved.last, "\(preview): \(harness.codes)")
            let gate = Self.checked(Input(tool: "Bash", preview: preview, topic: nil), topic: .absent)
            #expect(saved.tool == .bash, "\(preview)")
            #expect(gate.copy != nil && saved.inputPreview == gate.copy, "\(preview)")
            #expect(!saved.inputPreview.contains("description"), "\(preview)")
            #expect(!preview.contains("description") || saved.inputPreview != preview, "\(preview)")
        }
        #expect(harness.sink.saved.count == Self.described.count, "\(harness.codes)")
    }

    /// Armed: a prompt the gate keeps, for each reason, reaches no record
    /// and is logged with the gate's code; with the secrets unknown, a
    /// listed command is kept too.
    @Test func aKeptPromptCarriesNoCopyTowardThePhone() {
        let requests: [String] = IntakeHarness.requestIDs(Self.keptCases.count)
        for (request, row) in zip(requests, Self.keptCases) {
            let world: ApprovalSecretsFailClosedTests.World
            switch row.topic {
            case .value: world = ApprovalSecretsFailClosedTests.World(secrets: [Self.topic])
            case .unreadable: world = ApprovalSecretsFailClosedTests.World(secrets: nil)
            case .absent: world = ApprovalSecretsFailClosedTests.World(secrets: [])
            }
            world.receive(request, tool: row.input.tool, preview: row.input.preview)
            #expect(world.sink.saved.isEmpty, "\(row.note)")
            #expect(world.audits.count == 1 && world.audits.allSatisfy { $0.hasSuffix(" suppressed.gate." + row.kept.auditCode) },
                    "\(row.note): \(world.audits)")
        }
    }

    // MARK: - No copy, kept

    /// The intake's fold: a forward without the gate's copy is kept on the
    /// Mac (`previewNotStrictJSON`), and opens with nothing to save; a
    /// forward with it, and every keep, pass unchanged.
    @Test func aForwardWithoutACopyIsKept() {
        for tool in ApprovalTool.allCases {
            let forward: ApprovalClassification = .forward(tool)
            let folded: ApprovalClassification = forward.failingClosed(secretsKnown: true).requiringCopy(nil)
            #expect(folded == .suppress(.unclassifiable(.previewNotStrictJSON)), "\(tool)")
            let opened = ApprovalLifecycle.open(id: IntakeHarness.id(1), classification: folded, armed: true, now: 0)
            #expect(!opened.transition.effects.contains(.saveRecord), "\(tool)")
            #expect(forward.requiringCopy(Self.stale) == forward, "\(tool)")
        }
        for row in Self.keptCases {
            #expect(ApprovalClassification.suppress(row.kept).requiringCopy(nil) == .suppress(row.kept), "\(row.note)")
        }
    }

    // MARK: - Structure: the gate alone builds the copy, the intake keeps it

    static let gatePath = ApprovalChannelStructureTests.classificationPath
    static let intakePath = "Sources/NapCat/ApprovalIntake.swift"

    /// Where a source of the four Mac targets or the phone app names the
    /// gate's copy builder, line by line: its declaration, and its one call
    /// in the gate's last steps. No other source builds a copy.
    static let builderSites: [String: [String: Int]] = [
        gatePath: [
            "public static func forwardedPreview(toolName: String, inputPreview: String) -> String? {": 1,
            "guard let copy = forwardedPreview(toolName: toolName, inputPreview: inputPreview),": 1,
        ],
    ]
    static let builderPattern = #"\bforwardedPreview\b"#

    /// Where the gate names the copy it hands back: the parameter, cleared
    /// first, and set once, from the copy its last floor pass read.
    static let handBackSites: [String: Int] = [
        "public static func classify(toolName: String, inputPreview: String, copy checkedCopy: inout String?, topic: ApprovalFloorTopic,": 1,
        "checkedCopy = nil": 1,
        "checkedCopy = copy": 1,
    ]
    static let handBackPattern = #"\bcheckedCopy\b"#

    /// The gate's entry that hands the copy back: the tool name, the
    /// preview, the copy, the topic and the set, none with a default (the
    /// description is never an input), and the copy cleared first.
    static let coreHead = "public static func classify(toolName: String, inputPreview: String, copy checkedCopy: inout String?, "
        + "topic: ApprovalFloorTopic,\n                                policy: ApprovalForwardingSet) -> ApprovalClassification {\n"
        + "        checkedCopy = nil\n"
    /// `classify` is that entry, its copy set aside: the same answer.
    static let wrapper = "public static func classify(toolName: String, inputPreview: String, topic: ApprovalFloorTopic,\n"
        + "                                policy: ApprovalForwardingSet) -> ApprovalClassification {\n"
        + "        var copy: String?\n"
        + "        return classify(toolName: toolName, inputPreview: inputPreview, copy: &copy, topic: topic, policy: policy)\n    }\n"
    /// The copy is handed back right after the floor's last pass found
    /// nothing in it, directly before the one forward.
    static let handBack = "        " + ApprovalClassificationTests.floorPass("sent") + "\n        checkedCopy = copy\n        return .forward(row.tool)\n"

    /// The intake's lines that name a copy: its variable, handed to the
    /// gate on the gate's one call, the fold that keeps a forward without
    /// one, the lifecycle's perform it is handed to, and the decision
    /// path's own copy of a saved prompt. Nothing else sets or reads it.
    static let intakeCopySites: [String: Int] = [
        "func requiringCopy(_ copy: String?) -> ApprovalClassification {": 1,
        "forwardedTool == nil || copy != nil ? self : .suppress(.unclassifiable(.previewNotStrictJSON))": 1,
        "var copy: String?": 1,
        "let classification = ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, copy: &copy,": 2,
        ".requiringCopy(copy)": 1,
        "perform(opened.transition, for: id, classified: (classification, copy))": 1,
        "func receiveDecision(_ evidence: DecisionEvidence, copy: ForwardedCopy?, keys: PairedKeyStore,": 1,
        "let verification = DecisionVerifier.verify(evidence, copy: copy, keys: keys, audit: refusals)": 2,
    ]
    static let copyPattern = #"\bcopy\b"#
    /// The intake's chain, flattened: the gate's one call, which hands the
    /// copy back; its answer folded for unknown secrets and for a missing
    /// copy; that folded answer opened; and handed on with the copy to the
    /// lifecycle's perform, which saves the copy only for a forward.
    static let intakeChain: String = "let classification = ApprovalGate.classify(toolName: request.toolName, "
        + "inputPreview: request.inputPreview, copy: &copy, topic: Self.floorTopic(known), policy: .listedOnly)"
        + ".failingClosed(secretsKnown: known != nil) .requiringCopy(copy) "
        + "let opened = ApprovalLifecycle.open(id: id, classification: classification,"
    static let intakePerform: String = "perform(opened.transition, for: id, classified: (classification, copy))"

    /// Every Swift source of the four Mac targets and the phone app, by
    /// path, comment-stripped.
    static func sources() throws -> Sources {
        try LidGuardStructureTests.rawScanSources().map { ($0.name, LidGuardStructureTests.codeOnly($0.text)) }
    }

    static func copyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = PairingStructureTests.appSiteFailures(Self.builderPattern, in: sources, allowed: Self.builderSites,
                                                                       rule: "the gate alone builds a copy of a preview, once")
        let gate: String = ApprovalChannelStructureTests.text(Self.gatePath, in: sources)
        let intake: String = ApprovalChannelStructureTests.text(Self.intakePath, in: sources)
        if gate.isEmpty || intake.isEmpty { failures.append("the gate's or the intake's file is not read — the lock would be vacuous") }
        for copy in LidGuardStructureTests.constructorScanCopies(gate) {
            failures += ApprovalRecordPathStructureTests.siteFailures(Self.handBackPattern, in: copy, file: Self.gatePath,
                                                                      allowed: Self.handBackSites,
                                                                      rule: "the gate clears the copy it hands back, then sets it once")
        }
        for (text, rule) in [(Self.coreHead, "the gate's entry that hands the copy back clears it first"),
                             (Self.wrapper, "classify is that entry, its copy set aside"),
                             (Self.handBack, "the copy is handed back right after the floor's last pass, before the one forward")]
            where ApprovalChannelStructureTests.count(text, in: gate) != 1 {
            failures.append(rule)
        }
        for copy in LidGuardStructureTests.constructorScanCopies(intake) {
            failures += ApprovalRecordPathStructureTests.siteFailures(Self.copyPattern, in: copy, file: Self.intakePath,
                                                                      allowed: Self.intakeCopySites,
                                                                      rule: "the intake keeps the copy the gate handed back, and no other")
        }
        let flatIntake: String = MenuPanelStructureTests.flat(intake)
        if ApprovalChannelStructureTests.count(Self.intakeChain, in: flatIntake) != 1
            || ApprovalChannelStructureTests.count(Self.intakePerform, in: flatIntake) != 1 {
            failures.append("the intake folds the gate's answer for unknown secrets and a missing copy, and hands that answer on with the copy")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theGateAloneBuildsTheCopyAndTheIntakeKeepsIt() throws {
        let sources: Sources = try Self.sources()
        #expect(Self.copyFailures(sources).isEmpty, "\(Self.copyFailures(sources))")
        #expect(sources.contains { $0.name.hasPrefix("ios/NapCatPhone/NapCatPhone/") }, "vacuity: the phone app is read")
        #expect(sources.contains { $0.name == "Sources/NapCat/CloudKitApprovalRecords.swift" }, "vacuity: the record store is read")
        let mutate: (String, (String) -> String) -> Sources = { name, transform in ApprovalChannelStructureTests.mutate(sources, name, transform) }
        let ownCopy = "        let copy = ApprovalGate.forwardedPreview(toolName: request.toolName, inputPreview: request.inputPreview)\n"
        let builderCall = "\nlet zz = ApprovalGate.forwardedPreview(toolName: t, inputPreview: p)\n"
        // The lock can fail: the intake builds its own copy again, spelled
        // plainly, spaced or backticked, or sets the copy after the gate; a
        // copy built in the record store, the channel server or the phone;
        // a second call in the gate; and the gate handing back the relayed
        // text, its copy before the floor reads it, a copy it does not clear
        // first, a second copy, or another answer from `classify`.
        let mutants: [(String, Sources)] = [
            ("the intake builds its own copy again", mutate(Self.intakePath) {
                $0.replacingOccurrences(of: "        var copy: String?\n", with: ownCopy)
                    .replacingOccurrences(of: " copy: &copy,", with: "") }),
            ("the intake builds a copy, spaced", mutate(Self.intakePath) { $0 + "\nlet zz = ApprovalGate . forwardedPreview (toolName: t, inputPreview: p)\n" }),
            ("the intake builds a copy, backticked", mutate(Self.intakePath) { $0 + "\nlet zz = ApprovalGate.`forwardedPreview`(toolName: t, inputPreview: p)\n" }),
            ("the fold for a missing copy dropped", mutate(Self.intakePath) { $0.replacingOccurrences(of: ".requiringCopy(copy)", with: "") }),
            ("the fold for unknown secrets dropped", mutate(Self.intakePath) {
                $0.replacingOccurrences(of: ".failingClosed(secretsKnown: known != nil)", with: "") }),
            ("the gate's answer handed on unfolded", mutate(Self.intakePath) {
                $0.replacingOccurrences(of: "classified: (classification, copy))",
                                        with: "classified: (ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, "
                                            + "topic: .absent, policy: .listedOnly), copy))") }),
            ("the intake sets the copy after the gate", mutate(Self.intakePath) {
                $0.replacingOccurrences(of: DecisionSinkStructureTests.openLine,
                                        with: "        copy = request.inputPreview\n" + DecisionSinkStructureTests.openLine) }),
            ("a copy built in the record store", mutate("Sources/NapCat/CloudKitApprovalRecords.swift") { $0 + builderCall }),
            ("a copy built in the channel server", mutate(ApprovalChannelStructureTests.relayPath) { $0 + builderCall }),
            ("a copy built on the phone", mutate("ios/NapCatPhone/NapCatPhone/Model/RequestInbox.swift") { $0 + builderCall }),
            ("a second call in the gate", mutate(Self.gatePath) { $0 + builderCall }),
            ("the gate hands back the relayed text", mutate(Self.gatePath) {
                $0.replacingOccurrences(of: "        checkedCopy = copy\n", with: "        checkedCopy = inputPreview\n") }),
            ("the gate hands back its copy before the floor reads it", mutate(Self.gatePath) {
                $0.replacingOccurrences(of: "        checkedCopy = copy\n", with: "")
                    .replacingOccurrences(of: "        let sent: [ApprovalFloorString]", with: "        checkedCopy = copy\n        let sent: [ApprovalFloorString]") }),
            ("the gate does not clear the copy first", mutate(Self.gatePath) { $0.replacingOccurrences(of: "        checkedCopy = nil\n", with: "") }),
            ("the gate hands back a second copy", mutate(Self.gatePath) {
                $0.replacingOccurrences(of: "        checkedCopy = nil\n", with: "        checkedCopy = nil\n        checkedCopy = inputPreview\n") }),
            ("classify answers under another set", mutate(Self.gatePath) {
                $0.replacingOccurrences(of: "copy: &copy, topic: topic, policy: policy)", with: "copy: &copy, topic: topic, policy: .listedOnly)") }),
            ("the description an input of the entry", mutate(Self.gatePath) {
                $0.replacingOccurrences(of: "copy checkedCopy: inout String?, topic:", with: "copy checkedCopy: inout String?, description: String, topic:") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.copyFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: names that only contain the builder's or the
        // copy's, and comments naming them.
        let controls: Sources = mutate(Self.intakePath) {
            $0 + "\nlet zzForwardedPreviewCount = 0, forwardedPreviews = 1, copyCount = 2, zz_copy = 3\n"
                + LidGuardStructureTests.codeOnly("// The gate builds the copy: ApprovalGate.forwardedPreview(toolName:inputPreview:); copy = x.\n")
        }
        #expect(Self.copyFailures(controls).isEmpty, "over-match: \(Self.copyFailures(controls))")
    }
}
