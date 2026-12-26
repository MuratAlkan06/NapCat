// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// The project label of a session alert (`AlertProjectLabel`): its one maker
/// with each of its conditions, the untested name before it, and that neither
/// ever shows its text by itself.
struct AlertProjectLabelTests {
    typealias Shared = ApprovalChannelStructureTests

    static let topic = "napcat-test-8f3k2p"
    static let known: ApprovalFloorTopic = .value(Array(topic.utf8))

    /// A label for a test, by the real maker.
    static func label(_ text: String) throws -> AlertProjectLabel {
        try #require(AlertProjectLabel.make(text, topic: .absent))
    }

    // MARK: The maker

    static let labels: [String] = ["a", "7", "garden", "my garden", "garden-2._(old) & more, a+b", String(repeating: "a", count: 64)]

    @Test(arguments: labels)
    func aLabelKeepsItsExactBytes(text: String) throws {
        for topic in [ApprovalFloorTopic.absent, Self.known] {
            let made = try #require(AlertProjectLabel.make(text, topic: topic))
            #expect(Array(made.text.utf8) == Array(text.utf8))
        }
    }

    /// Text that is no label as it stands. The maker never repairs one.
    static let refused: [(name: String, text: String)] = [
        ("empty", ""),
        ("two spaces inside", "my  garden"),
        ("a space before", " garden"),
        ("a space after", "garden "),
        ("65 bytes", String(repeating: "a", count: 65)),
        ("a letter outside ASCII", "jardín"),
        ("a straight quote", "my \"garden\""),
        ("the marks of a sentence", "\u{201C}garden\u{201D}"),
        ("a line break inside", "gar\nden"),
        ("a line break at the end", "garden\n"),
        ("a slash", "a/garden"),
        ("no letter or digit", "..."),
    ]

    @Test func theMakerRefusesWhatIsNoLabel() {
        for row in Self.refused {
            #expect(AlertProjectLabel.make(row.text, topic: .absent) == nil, "\(row.name)")
            #expect(AlertProjectLabel.make(row.text, topic: Self.known) == nil, "\(row.name)")
        }
    }

    /// Names with a dot between two ASCII letters or digits, wherever in the
    /// name it stands: no alert names one. The last is 64 bytes long, with its
    /// one dot next to its end.
    static let dottedInside: [String] = [
        "example.com", "socket.io", "v1.2", "a. b.c", "a.b. c", "foo+bar.com", "(example.com)", "EXAMPLE.COM",
        String(repeating: "a", count: 62) + ".b",
    ]
    /// Names whose dots all stand elsewhere: named like any other.
    static let dottedElsewhere: [String] = [".napcat", "napcat.", "my. app", "sample-.com"]

    @Test func aDotBetweenTwoLettersOrDigitsGivesNoLabel() {
        for topic in [ApprovalFloorTopic.absent, Self.known] {
            for text in Self.dottedInside { #expect(AlertProjectLabel.make(text, topic: topic) == nil, "\(text)") }
            for text in Self.dottedElsewhere { #expect(AlertProjectLabel.make(text, topic: topic)?.text == text, "\(text)") }
        }
    }

    /// Every pair of characters the project label rule allows, around a dot
    /// inside a name and around the dot of a three-character one: a label
    /// comes out unless both are letters or digits.
    @Test func eachPairOfCharactersAroundADotIsJudgedAlike() {
        let lettersAndDigits: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        let others: [Character] = Array(" ._-()&+,")
        var refused = 0, made = 0
        for before in lettersAndDigits + others {
            for after in lettersAndDigits + others {
                let isBetween: Bool = lettersAndDigits.contains(before) && lettersAndDigits.contains(after)
                for text in ["a-\(before).\(after)-a", "\(before).\(after)"] where ApprovalProjectLabel.admitsOnTheWire(text) {
                    let label: String? = AlertProjectLabel.make(text, topic: .absent)?.text
                    #expect(label == (isBetween ? nil : text), "\(text)")
                    if label == nil { refused += 1 } else { made += 1 }
                }
            }
        }
        #expect(refused == 2 * 62 * 62 && made > 2_000, "non-vacuity: \(refused) refused, \(made) made")
    }

    /// The condition is an alert's alone: the project label rule, the label a
    /// session's link states and an offer shows, and the untested name take
    /// each of those names as they did.
    @Test func theProjectLabelRuleAndAnOffersLabelTakeTheSameNames() throws {
        let session = try #require(ReplyFrames.SessionID(Array("a4200001-0000-4abc-8def-000000000001".utf8)))
        let claude = try #require(ReplyFrames.ClaudeVersion(major: 2, minor: 1, patch: 0))
        let hello = ReplyFrames.Hello(kind: .terminal, session: session, claude: claude)
        for text in Self.dottedInside + Self.dottedElsewhere {
            let bytes = Array(text.utf8)
            #expect(ApprovalProjectLabel.accepts(text) && ApprovalProjectLabel.admitsOnTheWire(text), "\(text)")
            #expect(ApprovalProjectLabel.label(forProjectRoot: "/Users/someone/" + text) == text)
            #expect(hello.stamped(label: text)?.label == text)
            #expect(ReplyOfferContext.shown(label: bytes, tail: [])?.label == bytes, "\(text)")
            #expect(UntestedProjectName(fileBytes: bytes)?.text == text)
        }
    }

    /// A label that is the topic, begins with it, ends with it or holds it is
    /// refused; with the same text, no topic at all refuses nothing.
    @Test(arguments: [topic, topic + "-notes", "notes " + topic, "a " + topic + " b"])
    func aLabelThatHoldsTheTopicIsRefused(text: String) {
        #expect(AlertProjectLabel.make(text, topic: Self.known) == nil)
        #expect(AlertProjectLabel.make(text, topic: .absent)?.text == text, "non-vacuity: the text is a label")
    }

    /// A topic that cannot be looked for gives no label, whatever the text.
    @Test func anUnreadableOrEmptyTopicGivesNoLabel() {
        for text in Self.labels {
            #expect(AlertProjectLabel.make(text, topic: .unreadable) == nil)
            #expect(AlertProjectLabel.make(text, topic: .value([])) == nil)
        }
    }

    // MARK: The untested name

    /// A project file's bytes become the project label rule's own label, or
    /// no name at all.
    @Test func theFilesBytesGoThroughTheLabelRule() {
        func name(_ bytes: [UInt8]) -> String? { UntestedProjectName(fileBytes: bytes)?.text }
        #expect(name(Array("garden".utf8)) == "garden")
        #expect(name(Array(" my   garden ".utf8)) == "my garden", "trimmed and collapsed by the rule")
        #expect(name(Array(("my" + String(repeating: " ", count: 247) + "garden").utf8)) == "my garden", "255 bytes, read whole")
        for refused in ["", " ", "..", "garden\n", "jardín", "gar#den", String(repeating: "a", count: 65)] {
            #expect(name(Array(refused.utf8)) == nil, "\(refused.utf8.count) bytes")
        }
        #expect(name([0x67, 0xFF, 0x6E]) == nil, "bytes that are no text")
    }

    @Test func aNamePassesOnlyThroughTheMaker() throws {
        let name = try #require(UntestedProjectName(fileBytes: Array("garden".utf8)))
        let bytes = Array(Self.topic.utf8)
        #expect(name.label(topicBytes: bytes)?.text == "garden")
        #expect(name.label(topicBytes: nil) == nil, "a topic that is not known whole")
        #expect(name.label(topicBytes: []) == nil, "an empty one")
        let held = try #require(UntestedProjectName(fileBytes: Array((Self.topic + " x").utf8)))
        #expect(held.label(topicBytes: bytes) == nil)
    }

    /// Capital letters: a name keeps them, and a topic that has them is found.
    @Test func capitalLettersAreKeptAndSearched() throws {
        let name = try #require(UntestedProjectName(fileBytes: Array("My Garden-Topic-9".utf8)))
        #expect(name.label(topicBytes: Array("other".utf8))?.text == "My Garden-Topic-9")
        #expect(name.label(topicBytes: Array("Garden-Topic-9".utf8)) == nil)
    }

    @Test func twoOfOneTextAreEqual() throws {
        #expect(try Self.label("garden") == Self.label("garden"))
        #expect(try Self.label("garden") != Self.label("orchard"))
        #expect(UntestedProjectName(fileBytes: Array("garden".utf8)) == UntestedProjectName(fileBytes: Array(" garden".utf8)))
        #expect(UntestedProjectName(fileBytes: Array("garden".utf8)) != UntestedProjectName(fileBytes: Array("orchard".utf8)))
    }

    // MARK: Neither shows its text

    /// Everything that carries a name in memory, printed every way: no part
    /// of the name comes out.
    @Test func aNameIsNeverPrinted() throws {
        let text = "orchardzq7"
        let untested = try #require(UntestedProjectName(fileBytes: Array(text.utf8)))
        let name = SessionProjectName(untested: untested)
        let label = try Self.label(text)
        let finished = LidGuardMessageKind.sessionFinished(minutes: 1, folded: 1, stillWorking: 0, project: label)
        let waiting = LidGuardMessageKind.needsAttention(minutes: 1, stillWorking: 0, project: label)
        var digest = FinishAlertDigest()
        digest.fold(.finished(minutes: 1, project: name), stillWorking: 0, at: 0)
        digest.fold(.waiting(minutes: 1, project: name), stillWorking: 0, at: 0)
        let session = TrackedSession(firstSeen: 1, exactStart: true, lastTs: 1, lastEvent: "e", waitingBuzzed: false, project: name)
        let destination = NtfyDestination(server: "https://ntfy.sh", topic: Self.topic)
        let send = RecordedMessageSend(kind: finished, destination: destination, firedAt: Date(timeIntervalSince1970: 0))
        let values: [(String, Any)] = [
            ("the untested name", untested), ("the app's", name), ("the label", label), ("a kind", finished), ("the other kind", waiting),
            ("an array", [label]), ("an optional", Optional(label) as Any), ("an array of kinds", [finished, waiting]),
            ("an optional kind", Optional(waiting) as Any), ("an array of names", [name]), ("a session", session),
            ("sessions by id", ["id": session]), ("an event", FinishAlertEvent.finished(minutes: 1, project: name)),
            ("the fold's state", FinishAlertProject.one(name)), ("a digest", digest), ("a send", send),
        ]
        for (what, value) in values {
            var dumped = ""
            dump(value, to: &dumped)
            for printed in [String(describing: value), String(reflecting: value), "\(value)", dumped] {
                #expect(!printed.isEmpty)
                for part in ["orchard", "zq7", "chardz"] { #expect(!printed.contains(part), "\(what)") }
            }
        }
        #expect(String(describing: untested) == "project name (redacted)" && String(reflecting: untested) == "project name (redacted)")
        #expect(String(describing: label) == "project label (redacted)" && String(reflecting: label) == "project label (redacted)")
        #expect(Mirror(reflecting: untested).children.isEmpty && Mirror(reflecting: label).children.isEmpty)
        #expect(label.text == text, "non-vacuity: the label holds it")
    }

    // MARK: Structure

    static let labelPath = "Sources/NapCatWire/AlertProjectLabel.swift"
    static let floorPath = "Sources/NapCatWire/ApprovalFloor.swift"

    /// Where each step from a file's bytes to a label may stand, line by
    /// line, over the Mac's sources: the label is built on one line of its
    /// maker, the maker has one caller, the floor's question about the topic
    /// one, the app's door one, and a project file is read on one line.
    static let steps: [(pattern: String, sites: [String: [String]])] = [
        (#"\bAlertProjectLabel\s*(?:\.\s*init\s*)?\("#, [labelPath: ["return AlertProjectLabel(tested: text)"]]),
        (#"\binit\s*[?!]?\s*\("#, [labelPath: ["public init?(fileBytes bytes: [UInt8]) {", "private init(tested text: String) {"]]),
        (#"(?<!\w)\.\s*init\s*\(|\bSelf\s*\("#, [labelPath: []]),
        (#"\bAlertProjectLabel\s*\.\s*make\b"#, [
            labelPath: ["AlertProjectLabel.make(text, topic: topicBytes.map(ApprovalFloorTopic.value) ?? .unreadable)"]]),
        (#"\bisClear\s*\(\s*ofTopic\b"#, [
            labelPath: ["guard ApprovalFloor.isClear(ofTopic: topic, label: text) else { return nil }"],
            floorPath: ["static func isClear(ofTopic topic: ApprovalFloorTopic, label: String) -> Bool {"]]),
        (#"\.\s*label\s*\(\s*topicBytes\s*:"#, [
            "LidGuardController.swift": ["return name.untested.label(topicBytes: unreadable ? nil : Array(destination.topic.utf8))"]]),
        (#"\b(?:SessionProjectName|UntestedProjectName)\s*(?:\.\s*init\b|\()"#, [
            "BusyMarkerStore.swift": ["return UntestedProjectName(fileBytes: result.bytes).map(SessionProjectName.init(untested:))"]]),
        (#"\bprojectFileSuffix\b"#, [
            "BusyMarkerStore.swift": ["let url = root.appendingPathComponent(sessionID + ClaudeBusyConstants.projectFileSuffix)"],
            "ClaudeBusyConstants.swift": ["static let projectFileSuffix = \".project\""]]),
        (#"\bprojectNamesFlagName\b"#, [
            "ClaudeBusyConstants.swift": ["static let projectNamesFlagName = \"PROJECT_NAMES\""],
            "LidGuardController.swift": ["let flag = markerDirURL.appendingPathComponent(ClaudeBusyConstants.projectNamesFlagName)"]]),
        (#"\balertProjectLabel\b"#, [
            "FinishAlertController.swift": [
                "func alertProjectLabel(_ name: SessionProjectName, for destination: NtfyDestination) -> AlertProjectLabel?",
                "let label = item.project.name.flatMap { config.alertProjectLabel($0, for: destination) }"],
            "LidGuardController.swift": [
                "func alertProjectLabel(_ name: SessionProjectName, for destination: NtfyDestination) -> AlertProjectLabel? {"]]),
        (#"\bLidGuardPolicy\s*\.\s*naming\b"#, ["FinishAlertController.swift": ["let kind = LidGuardPolicy.naming(item.kind, label)"]]),
    ]

    /// A step whose pattern is read in the files its sites name alone (an
    /// initializer is every type's).
    static let fileScoped: Set<Int> = [1, 2]

    static func stepFailures(_ sources: Shared.Sources) -> [String] {
        var failures: [String] = []
        for (index, step) in steps.enumerated() {
            for (name, text) in sources where !fileScoped.contains(index) || step.sites[name] != nil {
                let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                let found = lines.filter { $0.range(of: step.pattern, options: .regularExpression) != nil }
                if found != step.sites[name] ?? [] { failures.append("'\(step.pattern)' in \(name): \(found)") }
            }
            for name in step.sites.keys where !sources.contains(where: { $0.name == name }) {
                failures.append("\(name) is not among the sources")
            }
        }
        return failures
    }

    @Test func aLabelHasOneMakerAndEachStepToItOneSite() throws {
        let sources = try Shared.pathSources()
        #expect(Self.stepFailures(sources) == [])
        func plant(_ file: String, _ line: String) -> Shared.Sources { Shared.mutate(sources, file) { $0 + "\n" + line + "\n" } }
        func swap(_ file: String, _ old: String, _ new: String) -> Shared.Sources {
            Shared.mutate(sources, file) { $0.replacingOccurrences(of: old, with: new) }
        }
        let mutants: [(String, Shared.Sources)] = [
            ("the initializer opened", swap(Self.labelPath, "private init(tested", "init(tested")),
            ("the initializer used by the untested name", plant(Self.labelPath, "let zz = AlertProjectLabel(tested: \"zz\")")),
            ("a label built elsewhere in the wire", plant("Sources/NapCatWire/AlertWire.swift", "let zz = AlertProjectLabel(tested: \"zz\")")),
            ("a label built in the app", plant("LidGuardPolicy.swift", "let zz = AlertProjectLabel . init (tested: \"zz\")")),
            ("a second initializer", plant(Self.labelPath, "extension AlertProjectLabel { public init(_ t: String) { text = t } }")),
            ("a second caller of the maker", plant("Sources/NapCatWire/ApprovalPreview.swift", "let zz = AlertProjectLabel.make(\"zz\", topic: .absent)")),
            ("a second caller of the floor's question", plant("Sources/NapCatWire/ApprovalClassification.swift", "let zz = ApprovalFloor.isClear(ofTopic: .absent, label: \"zz\")")),
            ("a label made with another topic in the app", plant("FinishAlertController.swift", "let zz = name.untested.label(topicBytes: Array(\"zz\".utf8))")),
            ("a name made in the app from a text", plant("MenuStateModel.swift", "let zz = UntestedProjectName(fileBytes: Array(\"zz\".utf8))")),
            ("a second read of a project file", plant("MenuStateModel.swift", "let zz = id + ClaudeBusyConstants.projectFileSuffix")),
            ("a second writer of the flag", plant("ClaudeActivityController.swift", "let zz = ClaudeBusyConstants.projectNamesFlagName")),
            ("a name attached before the send", plant("FinishAlertController.swift", "let zz = LidGuardPolicy.naming(kind, label)")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.stepFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }
}
