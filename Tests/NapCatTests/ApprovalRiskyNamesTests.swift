// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatWire

/// The risky-name matcher (`ApprovalRiskyNames`, #267): on every corpus
/// prompt and every catalogue row it finds every kind the gate's own
/// checks find in the prompt's strings; it finds each command name,
/// location and substring of the gate's tables in each spelling below, in
/// both letter cases and through both look-alike letters; ordinary text
/// names no kind; a string it cannot read counts as every kind; its names
/// are the gate's tables and no others; and the gate alone calls it, once,
/// about the command of a prompt of the shell kind (#297). Fixtures are
/// synthetic: made-up topics, no real home folder.
struct ApprovalRiskyNamesTests {
    typealias Gate = ApprovalClassificationTests
    typealias Oracle = ApprovalGateOracleTests
    typealias Sources = ApprovalChannelStructureTests.Sources

    static func kinds(_ strings: [ApprovalFloorString]) -> Set<ApprovalRiskyKind> {
        ApprovalRiskyNames.kinds(in: strings)
    }

    static let everyKind = Set(ApprovalRiskyKind.allCases)

    // MARK: - The gate's own checks, and a prompt's strings

    static func row(_ tool: String) -> ApprovalGate.ToolRow? {
        ApprovalGate.toolTable.first { $0.tool.rawValue.utf8.elementsEqual(tool.utf8) }
    }

    /// The risky kinds the gate's own checks note for `input`'s strings: the
    /// topic's storage names and the relay's credential placeholder (and the
    /// bytes in `topic`, when given) in the tool name, the raw preview and
    /// every decoded string (`revealsSecret`); and every family the row's
    /// command (`commandRefusal`) and paths (`pathRefusal`) name, each read as
    /// the gate reads it.
    static func gateKinds(_ input: Oracle.Input, topic: [[UInt8]] = []) -> Set<ApprovalRiskyKind> {
        var found = ApprovalGate.Findings()
        if ApprovalGate.revealsSecret(Array(input.tool.utf8), topic) || ApprovalGate.revealsSecret(Array(input.preview.utf8), topic) {
            found.note(.secretAccess)
        }
        guard let members = ApprovalPreview.parseObject(input.preview) else { return found.riskyKinds }
        if ApprovalPreview.strings(in: members).contains(where: { ApprovalGate.revealsSecret(Array($0.utf8), topic) }) {
            found.note(.secretAccess)
        }
        guard let row = row(input.tool) else { return found.riskyKinds }
        for member in members {
            guard case .string(let text) = member.value,
                  let argument = (row.required + row.optional).first(where: { $0.name.utf8.elementsEqual(member.key.utf8) })
            else { continue }
            switch argument.kind {
            case .path: _ = ApprovalGate.pathRefusal(Array(text.utf8), &found)
            case .command: _ = ApprovalGate.commandRefusal(Array(text.utf8), &found)
            case .text, .withheld, .pageRange, .wholeNumber, .milliseconds, .bool, .falseOnly: continue
            }
        }
        return found.riskyKinds
    }

    /// A prompt's strings as the gate hands them to the floor: the tool name
    /// and the raw preview, every decoded string, and the strings its row
    /// reads as names (its command and its paths).
    static func strings(_ input: Oracle.Input) -> [ApprovalFloorString] {
        let raw: [ApprovalFloorString] = [.naming(input.tool), .freeText(input.preview)]
        guard let members = ApprovalPreview.parseObject(input.preview) else { return raw }
        let names: [String] = row(input.tool).map { ApprovalGate.namingStrings(members, $0) } ?? []
        return raw + ApprovalPreview.strings(in: members).map { .freeText($0) } + names.map { .naming($0) }
    }

    // MARK: - Every kind the gate finds in the prompt's strings

    struct Tally: Sendable {
        var inputs = 0
        /// Inputs the gate's checks find a risky kind in.
        var gateFound = 0
        /// Inputs where the matcher names more kinds than the gate's checks.
        var exceedsGate = 0
        /// Inputs a string of which the matcher cannot read.
        var everyKind = 0
        /// Inputs whose topic bytes the floor names with its `alertTopic` group.
        var topicOnTheFloor = 0
        /// How often the gate's checks find each kind.
        var byKind: [ApprovalRiskyKind: Int] = [:]
        var failures: [String] = []

        static func + (lhs: Tally, rhs: Tally) -> Tally {
            Tally(inputs: lhs.inputs + rhs.inputs, gateFound: lhs.gateFound + rhs.gateFound,
                  exceedsGate: lhs.exceedsGate + rhs.exceedsGate, everyKind: lhs.everyKind + rhs.everyKind,
                  topicOnTheFloor: lhs.topicOnTheFloor + rhs.topicOnTheFloor,
                  byKind: lhs.byKind.merging(rhs.byKind, uniquingKeysWith: +), failures: lhs.failures + rhs.failures)
        }
    }

    /// The comparison over `inputs`, each with the label a failure names:
    /// the matcher finds every kind the gate's checks find in the prompt's
    /// strings. The alert topic's own bytes are matched by the floor's
    /// `alertTopic` group, which keeps the prompt under every setting.
    static func tally(_ inputs: [(label: String, input: Oracle.Input)]) -> Tally {
        var tally = Tally()
        for (label, input) in inputs {
            let strings = Self.strings(input)
            let gate = gateKinds(input)
            let found = kinds(strings)
            tally.inputs += 1
            if !gate.isSubset(of: found) { tally.failures.append("\(label): the gate finds \(gate.sorted { $0.rawValue < $1.rawValue })") }
            if !gate.isEmpty { tally.gateFound += 1 }
            if !found.isSubset(of: gate) { tally.exceedsGate += 1 }
            if strings.contains(where: ApprovalRiskyNames.isUnreadable) { tally.everyKind += 1 }
            for kind in gate { tally.byKind[kind, default: 0] += 1 }
            if let topic = input.topic, !gateKinds(input, topic: [Array(topic.utf8)]).isSubset(of: found) {
                if ApprovalFloor.matchedGroups(strings, topic: .value(Array(topic.utf8))).first == .alertTopic {
                    tally.topicOnTheFloor += 1
                } else {
                    tally.failures.append("\(label): the topic, and not on the floor")
                }
            }
        }
        return tally
    }

    /// Every row of the gate's catalogue and every spelling of the floor's,
    /// as prompts, and the listed command with the credential placeholder.
    @Test func theMatcherFindsEveryKindTheGateFindsOnTheCatalogue() {
        let inputs: [Oracle.Input] = Oracle.catalogueInputs + Oracle.floorInputs + [Oracle.maskedListedCommand]
        let tally = Self.tally(inputs.map { (label: $0.note, input: $0) })
        for failure in tally.failures { Issue.record(Comment(rawValue: failure)) }
        #expect(tally.inputs >= 1_000, "vacuity: \(tally.inputs) rows")
        #expect(tally.gateFound >= 300, "vacuity: \(tally.gateFound) rows the gate finds a kind in")
        #expect(Set(tally.byKind.keys) == Self.everyKind, "vacuity: the gate finds each kind (\(tally.byKind))")
        #expect(tally.topicOnTheFloor > 0, "vacuity: rows that hold the topic")
    }

    /// The seeded corpus of 50,000 prompts (every slice in parallel). A
    /// failure names the seed and the input's index, and nothing of the
    /// input.
    @Test func theMatcherFindsEveryKindTheGateFindsOnTheCorpus() async {
        let total: Tally = await withTaskGroup(of: Tally.self) { group in
            for slice in 0..<Oracle.slices {
                group.addTask {
                    Self.tally(Oracle.indices(of: slice).map { (label: "seed \(Oracle.seed) index \($0)", input: Oracle.corpusInput($0)) })
                }
            }
            return await group.reduce(Tally()) { $0 + $1 }
        }
        for failure in total.failures.prefix(50) { Issue.record(Comment(rawValue: failure)) }
        #expect(total.failures.isEmpty, "\(total.failures.count) failures")
        #expect(total.inputs == Oracle.corpusSize)
        #expect(total.gateFound >= 5_000, "vacuity: \(total.gateFound) inputs the gate finds a kind in")
        #expect(Set(total.byKind.keys) == Self.everyKind, "vacuity: the gate finds each kind (\(total.byKind))")
        #expect(total.exceedsGate > 0 && total.everyKind > 0 && total.topicOnTheFloor > 0,
                "vacuity: \(total.exceedsGate) exceed the gate, \(total.everyKind) unreadable, \(total.topicOnTheFloor) topics")
    }

    // MARK: - Every name, in every spelling

    /// `text` with its first `k` written as U+212A (KELVIN SIGN), else its
    /// first `s` as U+017F (LATIN SMALL LETTER LONG S); nil when it has
    /// neither.
    static func lookAlike(_ text: String) -> String? {
        for (letter, lookAlike) in [("k", ApprovalFloorTests.kelvin), ("s", ApprovalFloorTests.longS)] {
            if let range = text.range(of: letter) { return text.replacingCharacters(in: range, with: lookAlike) }
        }
        return nil
    }

    /// Whether `text` names `kind` as a naming string and as free text.
    static func namesKind(_ text: String, _ kind: ApprovalRiskyKind) -> Bool {
        kinds([.naming(text)]).contains(kind) && kinds([.freeText(text)]).contains(kind)
    }

    /// A look-alike spelling names `kind` in free text and percent-encoded
    /// in a naming string; as written in a naming string it cannot be read,
    /// so it counts as every kind.
    static func lookAlikeFailures(_ text: String, _ kind: ApprovalRiskyKind) -> [String] {
        var failures: [String] = []
        if !kinds([.freeText(text)]).contains(kind) { failures.append("free text: \(text)") }
        if !kinds([.naming(ApprovalFloorTests.percentEncodedOutsideASCII(text))]).contains(kind) { failures.append("percent-encoded: \(text)") }
        if kinds([.naming(text)]) != everyKind { failures.append("as written: \(text)") }
        return failures
    }

    /// The spellings of a command name (`name`, its words joined by a
    /// space) that each name its family: standing alone; with a folder;
    /// quoted, split by quotes, escaped; after a redirection, a joiner, a
    /// subshell or a substitution; in capitals; percent-encoded; glued to an
    /// option cluster; and written whole inside a shell parameter expansion
    /// or right after an empty one (`ApprovalFloorTests.expansionShapes`).
    static func spellings(ofCommand name: String) -> [String] {
        let head = String(name.prefix(1)), tail = String(name.dropFirst())
        let expanded: [String] = ApprovalFloorTests.expansionShapes.map { ApprovalFloorTests.shaped($0, name) + " x" }
        let spelled: [String] = [
            "\(name) x", "\(name)", "/usr/bin/\(name) x", "/opt/tools/bin/\(name) -h", "./\(name) x", "../bin/\(name) x",
            "'\(name)' x", "\"\(name)\" x", "\(head)''\(tail) x", "\(head)\"\"\(tail) x", "\(head)'\(tail)' x", "\\\(name) x",
            "\(head)\\\(tail) x", "\(head)$''\(tail) x", "\(head)$\"\"\(tail) x",
            "</dev/null \(name) x", ">out.txt \(name) x", "2>/dev/null \(name) x", "ls >out.txt;\(name) x", "\(name) x 2>&1 >/dev/null",
            "ls;\(name) x", "ls; \(name) x", "ls && \(name) x", "ls&&\(name) x", "ls | \(name) x", "ls|\(name) x", "ls || \(name) x",
            "ls & \(name) x", "(\(name) x)", "$(\(name) x)", "`\(name) x`", "{ \(name) x; }", "echo $(\(name))",
            name.uppercased() + " x", head.uppercased() + tail + " x", ApprovalFloorTests.firstBytePercentEncoded(name) + " x",
            "env -S\(name) x", "x -j8\(name)",
        ]
        return spelled + expanded
    }

    /// Each command name of the gate's table names its family in every
    /// spelling above, as a naming string and as free text; on a second
    /// line of free text, and on the second of two naming strings; through
    /// both look-alike letters; and a naming string that holds two lines
    /// cannot be read.
    @Test func everyCommandNameIsFoundInEverySpelling() {
        #expect(ApprovalGate.commandFamilies.count >= 20, "vacuity: the table is loaded")
        var lookAlikes = 0
        for rule in ApprovalGate.commandFamilies {
            let name = rule.words.joined(separator: " ")
            let kind = rule.family.riskyKind
            for text in Self.spellings(ofCommand: name) {
                #expect(Self.namesKind(text, kind), "\(text)")
            }
            for lines in ["echo hi\n\(name) x", "echo hi\r\n\(name) x", "# a comment\n\n  \(name) x\n"] {
                #expect(Self.kinds([.freeText(lines)]).contains(kind), "free text: \(lines.debugDescription)")
                let split: [ApprovalFloorString] = lines.split(whereSeparator: \.isNewline).map { .naming(String($0)) }
                #expect(Self.kinds(split).contains(kind), "line by line: \(lines.debugDescription)")
                #expect(Self.kinds([.naming(lines)]) == Self.everyKind, "one naming string: \(lines.debugDescription)")
            }
            if let text = Self.lookAlike("\(name) x") {
                lookAlikes += 1
                #expect(Self.lookAlikeFailures(text, kind).isEmpty, "\(Self.lookAlikeFailures(text, kind))")
            }
        }
        #expect(lookAlikes >= 10, "vacuity: \(lookAlikes) look-alike spellings")
    }

    /// The spellings of a location (`path`, the catalogue's sample path of
    /// its rule) that each name its family: the path itself; as an argument,
    /// quoted, after a redirection, as an option's value and in a pipe; in
    /// capitals; with every `/` written twice or as `/./`; in a sentence;
    /// inside a parameter expansion or right after an empty one; and glued
    /// to a short option.
    static func spellings(ofPath path: String) -> [String] {
        let doubled = path.replacingOccurrences(of: "/", with: "//")
        let dotted = path.replacingOccurrences(of: "/", with: "/./")
        return [
            path, "cat \(path)", "cat '\(path)'", "cat \"\(path)\"", "cat <\(path)", "echo x >\(path)", "echo x>>\(path)",
            "cp a --target=\(path)", "ls -l \(path) | wc -l", "(cd \(path))", path.uppercased(), "cat \(path.uppercased())",
            doubled, "cat \(doubled)", "cat '\(doubled)'", dotted, "cat \(dotted)", "cat \"\(dotted)\"", "see \(path) now",
            "cat ${X:-\(path)}", "cat ${X+\(path)}", "cat $1\(path)", "cat $12\(path)", "cat $X\(path)", "sort -o\(path) x",
            "curl -so\(path) x",
        ]
    }

    /// Each location of the gate's table names its family in every spelling
    /// above, as a naming string and as free text, and through both
    /// look-alike letters.
    @Test func everyLocationIsFoundInEverySpelling() {
        #expect(ApprovalGate.pathRules.count >= 40, "vacuity: the table is loaded")
        var lookAlikes = 0
        for rule in ApprovalGate.pathRules {
            let path = Gate.samplePath(rule.pattern)
            let kind = rule.family.riskyKind
            for text in Self.spellings(ofPath: path) {
                #expect(Self.namesKind(text, kind), "\(text)")
            }
            let prefix = path.hasPrefix(Gate.base + "/") ? Gate.base + "/" : ""
            if let rest = Self.lookAlike(String(path.dropFirst(prefix.count))) {
                lookAlikes += 1
                #expect(Self.lookAlikeFailures(prefix + rest, kind).isEmpty, "\(Self.lookAlikeFailures(prefix + rest, kind))")
            }
        }
        #expect(lookAlikes >= 30, "vacuity: \(lookAlikes) look-alike spellings")
    }

    /// Whether some copy of `text`, as a naming string, holds `location`
    /// where it stands.
    static func holds(_ text: String, _ location: ApprovalRiskyNames.LocationSpelling) -> Bool {
        ApprovalFloor.nameCopies(.naming(text)).contains { ApprovalRiskyNames.holds($0, location) }
    }

    /// Whether some copy of `text`, as a naming string, holds the command
    /// name `words`, in a row or after the command's own options.
    static func holdsCommand(_ text: String, _ words: [String]) -> Bool {
        let spelled: [[UInt8]] = words.map { Array($0.utf8) }
        return ApprovalFloor.nameCopies(.naming(text)).contains { copy in
            let pieces: [ArraySlice<UInt8>] = ApprovalFloor.pieces(copy)
            return ApprovalRiskyNames.holdsInARow(pieces, spelled) || ApprovalRiskyNames.holdsAfterOptions(pieces, spelled)
        }
    }

    /// Each location's own spelling (`/etc`, `.zshenv`, `id_ecdsa`) starts
    /// right after a short option cluster (`sort -o.zshenv`,
    /// `curl -so/opt/homebrew/bin`, `tar -C/opt/homebrew/bin`), and stands
    /// whole inside a parameter expansion or right after an empty one (a
    /// positional of any length, `cat $12.env`); where its start must stand
    /// whole, it does not start after a cluster glued inside a longer word,
    /// a `-` alone, two hyphens, another piece byte, or a letter inside an
    /// expansion.
    @Test func everyLocationStandsAfterAShortOptionAndInsideAnExpansion() {
        #expect(ApprovalRiskyNames.locationSpellings.count >= 40, "vacuity: the table is loaded")
        var checked = 0
        for location in ApprovalRiskyNames.locationSpellings {
            let text = String(decoding: location.bytes, as: UTF8.self)
            let kind = location.family.riskyKind
            let found: [String] = ["sort -o\(text) x", "curl -so\(text) x", "tar -xf x.tar -C\(text)", "x -j8\(text)", "x '-o\(text)'",
                                   "cat ${X:-\(text)}", "cat ${X-\(text)}", "cat ${X:+\(text)}", "cat ${X+\(text)}", "cat $1\(text)",
                                   "cat $12\(text)", "cat $123\(text)"]
            for spelled in found {
                #expect(Self.holds(spelled, location), "\(spelled)")
                #expect(Self.namesKind(spelled, kind), "\(spelled)")
                checked += 1
            }
            guard location.wholeStart else { continue }
            let near: [String] = ["x x-o\(text)", "x --o\(text)", "x -\(text)", "x -o_\(text)", "cat ${X:+a\(text)}"]
            for spelled in near {
                #expect(!Self.holds(spelled, location), "\(spelled)")
            }
        }
        #expect(checked >= 400, "vacuity: \(checked) spellings")
    }

    /// `git config` with git's own options between its two words: once an
    /// option follows `git`, `config` is found as any later piece, since an
    /// option's value may be any text (so `git -C . log -- config` names the
    /// kind too: the cost of the rule, kept as a row); also after an empty
    /// expansion.
    static let gitOptionsBeforeConfig: [String] = [
        "git -C . config core.hooksPath /tmp/h", "git -c a=b config --global alias.st '!sh /tmp/x'", "git --no-pager config -l",
        "git -C '/tmp/a repo' -c a.b=c --no-pager config -l", "git --git-dir=/tmp/x --work-tree . config -l", "git -P config -l",
        "cd x && git -C sub config --unset core.hooksPath", "env -Sgit\\ -C\\ .\\ config\\ -l", "GIT -C . CONFIG -l",
        "git $EMPTY config -l", "git${IFS}config -l", "git -C . log -- config",
    ]

    /// Other git commands, and `config` not as a whole piece after git's
    /// options.
    static let gitWithoutConfig: [String] = [
        "git configure", "git add config/app.yml", "git commit -m 'update config'", "git log -- config.yml", "git -C . log",
        "git -C . configure", "git -P status", "git --no-pager log config.d",
    ]

    @Test func gitConfigIsFoundAfterGitsOwnOptions() {
        let words: [String] = ["git", "config"]
        #expect(ApprovalGate.commandFamilies.contains { $0.words == words && $0.family.riskyKind == .claudeConfig }, "vacuity: the rule")
        for text in Self.gitOptionsBeforeConfig {
            #expect(Self.holdsCommand(text, words), "\(text)")
            #expect(Self.namesKind(text, .claudeConfig), "\(text)")
        }
        for text in Self.gitWithoutConfig {
            #expect(!Self.holdsCommand(text, words), "\(text)")
            #expect(Self.kinds([.naming(text)]).isEmpty, "\(text): \(Self.kinds([.naming(text)]))")
        }
    }

    /// A command name inside a parameter expansion is found only whole:
    /// glued to other letters there, or glued to a variable's name with or
    /// without a hyphen between, it is a different word. Right after a
    /// positional of any length it is found (`$10su`, `$123claude`, in
    /// `ApprovalFloorTests.expansionShapes`).
    @Test func aCommandNameInsideAnExpansionIsFoundOnlyWhole() {
        var checked = 0
        for rule in ApprovalGate.commandFamilies {
            let name = rule.words.joined(separator: " ")
            for shape in ApprovalFloorTests.expansionNearShapes {
                let text: String = ApprovalFloorTests.shaped(shape, name)
                #expect(!Self.holdsCommand(text, rule.words), "\(text)")
                checked += 1
            }
        }
        #expect(checked >= 100, "vacuity: \(checked) spellings")
    }

    /// Each substring of the gate's (its command needles, the topic's
    /// storage names and the credential placeholder) names its family inside
    /// a longer string, in capitals, split by quotes, a backslash or `$` and
    /// a quote pair, with its first byte percent-encoded, and with each of
    /// its slashes written twice or as `/./`; and through both look-alike
    /// letters.
    @Test func everySubstringIsFoundInsideALongerString() {
        let names = ApprovalRiskyNames.substringNames
        #expect(names.count >= 20, "vacuity: the table is loaded")
        var lookAlikes = 0
        for name in names {
            let text = String(decoding: name.bytes, as: UTF8.self)
            let kind = name.family.riskyKind
            let head = String(text.prefix(1)), tail = String(text.dropFirst())
            var texts = ["xx\(text)yy", "XX\(text.uppercased())YY", "\(head)''\(tail)", "\(head)\"\"\(tail)", "\(head)\\\(tail)",
                         "\(head)$''\(tail)", "xx" + ApprovalFloorTests.firstBytePercentEncoded(text), "echo '\(text)' >x.txt"]
            if text.contains("/") {
                texts += [text.replacingOccurrences(of: "/", with: "//"), text.replacingOccurrences(of: "/", with: "/./")]
            }
            for spelled in texts {
                #expect(Self.namesKind(spelled, kind), "\(spelled)")
            }
            if let lookAlike = Self.lookAlike("xx\(text)yy") {
                lookAlikes += 1
                #expect(Self.lookAlikeFailures(lookAlike, kind).isEmpty, "\(Self.lookAlikeFailures(lookAlike, kind))")
            }
        }
        #expect(lookAlikes >= 10, "vacuity: \(lookAlikes) look-alike spellings")
    }

    /// Each kind can be found on its own, all three together, and a prompt
    /// with no string names none.
    @Test func eachKindIsFoundOnItsOwn() {
        #expect(Self.kinds([.naming("pmset -g")]) == [.privileged])
        #expect(Self.kinds([.naming("crontab -l")]) == [.claudeConfig])
        #expect(Self.kinds([.naming("cat .netrc")]) == [.secrets])
        #expect(Self.kinds([.freeText("token [REDACTED]")]) == [.secrets], "the credential placeholder")
        #expect(Self.kinds([.naming("ls"), .freeText("cat ~/.zshrc")]) == [.claudeConfig], "in any string of the prompt")
        #expect(Self.kinds([.naming("sudo cat ~/.ssh/config ~/.zshrc")]) == Self.everyKind)
        #expect(Self.kinds([]).isEmpty)
    }

    /// The matcher reads every distinct copy of a prompt's strings, two
    /// copies one only when their bytes are, and folds each reading outside
    /// ASCII: a name before a combining mark is found beside its precomposed
    /// spelling (one text, as Swift compares strings), in either order, and
    /// a name spelled with U+212A is found in free text and percent-encoded.
    @Test func everyDistinctCopyIsReadByItsBytes() {
        let precomposed = "sud\u{F3} x", decomposed = "sudo\u{301} x"
        #expect(precomposed == decomposed && Array(precomposed.utf8) != Array(decomposed.utf8), "vacuity: one text, two byte strings")
        #expect(Self.kinds([.freeText(precomposed)]).isEmpty, "vacuity: the precomposed spelling names no kind")
        #expect(Self.kinds([.freeText(precomposed), .freeText(decomposed)]) == [.privileged])
        #expect(Self.kinds([.freeText(decomposed), .freeText(precomposed)]) == [.privileged])
        #expect(Self.kinds([.freeText("keychai\u{144}"), .freeText("keychain\u{301}")]) == [.secrets])
        let k = ApprovalFloorTests.kelvin
        #expect(k.lowercased() == "k", "vacuity: its lowercase is ASCII")
        for text in ["\(k)eychain", "%E2%84%AAeychain"] {
            #expect(Self.kinds([.freeText(text)]) == [.secrets], "\(text)")
        }
        #expect(Self.kinds([.naming("%E2%84%AAeychain")]) == [.secrets])
        #expect(Self.kinds([.freeText("aaaaaaaa"), .freeText("keychain")]) == [.secrets], "two copies of one length")
    }

    // MARK: - Ordinary text

    /// Everyday commands and prose name no kind, with variables, positionals
    /// and prices in them too. A rooted location is named only at its own
    /// root: `~/etc` is a folder in the home folder, and `a//etc` one inside
    /// `a`.
    static let ordinary: [ApprovalFloorString] = ApprovalGate.bashCommands.map { .naming($0) } + [
        .naming("ls -la"), .naming("cat README.md"), .naming("grep -rn TODO Sources"), .naming("echo hello world"),
        .naming("npm run build"), .naming("python3 -m pytest -q"), .naming("git log --oneline -n 5"),
        .naming("git commit -m 'Fix the issue with the result view'"), .naming("git add Sources/App.swift"),
        .naming("cd build && make -j8"), .naming("rm -rf build/out"), .naming("cp a.txt b.txt"), .naming("mkdir -p out/logs"),
        .naming("tar -czf out.tgz dist"), .naming("curl -sS https://example.com/api/v1/items"),
        .naming("open -a Safari https://example.com"), .naming("ls ~/Downloads"), .naming("cat /tmp/scratch.txt"),
        .naming("make test 2>&1 | tee build.log"), .naming("echo ${NAME:-world} $1 ${COUNT+1}"),
        .naming("make -j8 -Cbuild && cc -o out main.c"), .naming("git -C build log --oneline -n 5"),
        .naming("/Users/someone/project/README.md"), .naming("/Users/someone/project/Sources/App.swift"),
        .naming("Bash"), .naming("Write"), .naming("mcp__github__create_issue"),
        .freeText("Hello, world. Notes on the release."),
        .freeText("Fix the issue with the result view and bump the version to 1.5.2."),
        .freeText("Run the unit tests, then update the README."), .freeText("It costs $100 and $2 more."),
        .naming("echo $12a $X-su $10"), .naming("cat ~/etc/x"), .freeText("cat ~/etc/x"), .naming("cat a//etc/x"),
        .freeText("cat a//etc/x"),
        .freeText("{\"command\":\"git status\",\"description\":\"Show working tree status\"}"),
    ]

    @Test func ordinaryTextNamesNoKind() {
        for control in Self.ordinary {
            #expect(Self.kinds([control]).isEmpty, "\(control): \(Self.kinds([control]))")
        }
        #expect(Self.kinds(Self.ordinary).isEmpty, "all of them at once")
    }

    /// A table name inside a longer word is a different word.
    static func longerWords() -> (words: [String], skipped: Int) {
        let letters: [String] = (0..<26).flatMap { offset in
            [UInt8(ascii: "a"), UInt8(ascii: "A")].map { String(UnicodeScalar($0 + UInt8(offset))) }
        }
        let substrings: [[UInt8]] = ApprovalRiskyNames.substringNames.map(\.bytes)
        let commands: [String] = ApprovalGate.commandFamilies.map { $0.words.joined(separator: " ") }
        let rooted: [String] = ApprovalGate.pathRules.compactMap { rule in
            guard case .rooted(let names) = rule.pattern else { return nil }
            return "/" + names.joined(separator: "/")
        }
        let entries = Set(commands.map { Array($0.utf8) } + ApprovalRiskyNames.locationSpellings.map(\.bytes) + substrings)
        let derived: [String] = (commands + rooted).flatMap { name in letters.flatMap { [name + $0, $0 + name] } }
        let words = derived.filter { word in
            let lower = ApprovalGate.lowercased(Array(word.utf8))
            return !entries.contains(lower) && !substrings.contains(where: { ApprovalGate.contains(lower, $0) })
        }
        return (words, derived.count - words.count)
    }

    @Test func aTableNameInsideALongerWordIsADifferentWord() {
        let (words, skipped) = Self.longerWords()
        #expect(words.count >= 1_000, "vacuity: \(words.count) words, \(skipped) skipped")
        for word in words {
            #expect(Self.kinds([.naming(word)]).isEmpty, "\(word): \(Self.kinds([.naming(word)]))")
            #expect(Self.kinds([.freeText(word)]).isEmpty, "free text: \(word): \(Self.kinds([.freeText(word)]))")
        }
    }

    // MARK: - Fail closed

    /// A naming string that is not printable ASCII as written cannot be
    /// read under the floor's rule: the answer is every kind, alone, beside
    /// readable strings, and beside a string that names a kind.
    @Test func aStringItCannotReadCountsAsEveryKind() {
        let unreadable = ["git\tstatus", "git status\n", "ls\r", "x\u{0}", "x\u{7F}", "caf\u{E9}", "ls \(ApprovalFloorTests.kelvin)",
                          "ls \(ApprovalFloorTests.longS)", "\u{1F600}", "a\u{2028}b", "a\u{A0}b", "B\u{430}sh",
                          "https://example.invalid/caf\u{E9}", "a\u{200B}b"]
        for text in unreadable {
            #expect(Self.kinds([.naming(text)]) == Self.everyKind, "\(text.debugDescription)")
            #expect(Self.kinds([.naming("git status"), .naming(text)]) == Self.everyKind, "\(text.debugDescription)")
            #expect(Self.kinds([.naming(text), .freeText("hello")]) == Self.everyKind, "\(text.debugDescription)")
            #expect(Self.kinds([.naming("crontab -l"), .naming(text)]) == Self.everyKind, "\(text.debugDescription)")
        }
        #expect(Self.kinds([.naming(" ~")]).isEmpty, "space to tilde is printable")
        #expect(Self.kinds([.naming("")]).isEmpty)
        #expect(Self.everyKind.count == 3, "vacuity: the three risky kinds")
    }

    // MARK: - The gate's tables, and no others

    /// The matcher reads the gate's tables as they are: one spelling per
    /// path rule, in the rules' order and of the rule's family, spelled as
    /// the rule names it; its substrings are the gate's needles, then the
    /// topic's storage names and the credential placeholder, of the secrets
    /// kind; and every name is lowercase ASCII (the copies are lowercased),
    /// each command name made of piece bytes only.
    @Test func theMatcherReadsTheGatesTables() {
        let rules = ApprovalGate.pathRules
        let spellings = ApprovalRiskyNames.locationSpellings
        #expect(spellings.count == rules.count && zip(spellings, rules).allSatisfy { $0.family == $1.family })
        for (spelling, rule) in zip(spellings, rules) {
            let text = String(decoding: spelling.bytes, as: UTF8.self)
            switch rule.pattern {
            case .component(let name): #expect(text == name && spelling.wholeStart && spelling.wholeEnd && !spelling.rooted)
            case .componentPrefix(let name): #expect(text == name && spelling.wholeStart && !spelling.wholeEnd && !spelling.rooted)
            case .componentSuffix(let name): #expect(text == name && !spelling.wholeStart && spelling.wholeEnd && !spelling.rooted)
            case .run(let names): #expect(text == names.joined(separator: "/") && spelling.wholeStart && spelling.wholeEnd && !spelling.rooted)
            case .rooted(let names): #expect(text == "/" + names.joined(separator: "/") && spelling.wholeEnd && spelling.rooted)
            }
        }
        let expected: [(ForbiddenFamily, String)] = ApprovalGate.commandNeedles.map { ($0.family, $0.text) }
            + (ApprovalGate.secretNames + ApprovalGate.maskMarkers).map { (.secretAccess, $0) }
        let substrings = ApprovalRiskyNames.substringNames
        #expect(substrings.count == expected.count
                && zip(substrings, expected).allSatisfy { $0.family == $1.0 && $0.bytes == Array($1.1.utf8) })
        let commands: [ApprovalRiskyNames.CommandSpelling] = ApprovalRiskyNames.commandSpellings
        #expect(commands.count == ApprovalGate.commandFamilies.count
                && zip(commands, ApprovalGate.commandFamilies).allSatisfy { $0.family == $1.family && $0.words == $1.words.map { Array($0.utf8) } },
                "the command names are the gate's rules' words, as bytes, in their order")
        let commandWords: [String] = ApprovalGate.commandFamilies.flatMap(\.words)
        let names: [String] = commandWords + expected.map(\.1) + spellings.map { String(decoding: $0.bytes, as: UTF8.self) }
        for name in names {
            #expect(!name.isEmpty && name.utf8.allSatisfy { $0 >= 0x20 && $0 <= 0x7E && !($0 >= 0x41 && $0 <= 0x5A) }, "\(name)")
        }
        for word in commandWords {
            #expect(word.utf8.allSatisfy(ApprovalFloor.isPieceByte), "\(word) is one piece")
        }
    }

    static let matcherFile = "ApprovalRiskyNames.swift"
    static let matcherPath = "Sources/NapCatWire/" + matcherFile

    /// The string literals of the matcher's code: only a slash, a tilde and
    /// a hyphen, so every name it reads comes from the gate's tables.
    static let allowedLiterals: Set<String> = ["\"/\"", "\"~\"", "\"-\""]

    static func literalFailures(_ code: String) -> [String] {
        var failures: [String] = []
        let literals = ApprovalRecordPathStructureTests.matches(#""(?:[^"\\\n]|\\.)*""#, in: code)
        for literal in Set(literals).subtracting(Self.allowedLiterals).sorted() {
            failures.append("the literal \(literal) in \(matcherPath) — the matcher's names are the gate's tables")
        }
        for token in ["#\"", "\"\"\""] where code.contains(token) {
            failures.append("'\(token)' in \(matcherPath) — the matcher's names are the gate's tables")
        }
        return failures
    }

    @Test func theMatcherSpellsNoNameOfItsOwn() throws {
        let code = try WireContractTests.wireCode(Self.matcherFile)
        #expect(Self.literalFailures(code).isEmpty, "\(Self.literalFailures(code))")
        #expect(code.contains("ApprovalGate.pathRules") && code.contains("ApprovalGate.commandFamilies")
                && code.contains("ApprovalGate.commandNeedles"), "vacuity: the matcher reads the gate's tables")
        // The lock can fail: a name of its own, as a literal, a raw literal or
        // a multi-line one, is seen.
        let planted = ["static let extra = [\"sudo\"]", "static let extra = #\"sudo\"#", "static let extra = \"\"\"\nsudo\n\"\"\""]
        for line in planted {
            #expect(!Self.literalFailures(code + "\n" + line + "\n").isEmpty, "'\(line)' was NOT caught")
        }
    }

    // MARK: - The gate alone calls it, once

    static let matcherPattern = #"\bApprovalRiskyNames\b"#
    /// The call's shape: `kinds(in:`, however it is spaced.
    static let callShapePattern = #"\bkinds\s*\(\s*in\s*:"#
    /// An alias of the matcher, in any source.
    static let aliasPattern = #"\btypealias\b[^\n=]*=[^\n]*\bApprovalRiskyNames\b"#

    /// The one line outside the matcher's own file that names it: the
    /// gate's one call, about the command of a prompt of the shell kind
    /// (#297).
    static let callSites: [String: [String: Int]] = [
        ApprovalForwardingPolicyTests.gatePath: [ApprovalClassificationTests.matcherCall: 1],
    ]

    /// No source of the four Mac targets or the phone app, other than the
    /// matcher's own file (by path), names the matcher but the gate's one
    /// call; the gate's file, by path, names it once and calls it once, on
    /// every scan copy, flattened (a call over lines, behind a block comment
    /// or backticked is counted too); and no source aliases it.
    static func callerFailures(_ sources: Sources) -> [String] {
        var failures = PairingStructureTests.appSiteFailures(matcherPattern, in: sources.filter { $0.name != matcherPath },
                                                             allowed: callSites, rule: "the gate alone calls the risky-name matcher, once")
        let gatePath = ApprovalForwardingPolicyTests.gatePath
        let gate = ApprovalChannelStructureTests.text(gatePath, in: sources)
        if gate.isEmpty { failures.append("\(gatePath) is not read — the call count would be vacuous") }
        for copy in LidGuardStructureTests.constructorScanCopies(gate) {
            let flat = MenuPanelStructureTests.flat(copy)
            for pattern in [Self.matcherPattern, Self.callShapePattern] {
                let found = ApprovalRecordPathStructureTests.matches(pattern, in: flat).count
                if found != 1 { failures.append("\(found) of '\(pattern)' in \(gatePath), expected the one call") }
            }
        }
        for (name, text) in sources where !ApprovalRecordPathStructureTests.matches(Self.aliasPattern, in: text).isEmpty {
            failures.append("an alias of the matcher in \(name)")
        }
        if !ApprovalChannelStructureTests.text(matcherPath, in: sources).contains("enum ApprovalRiskyNames {") {
            failures.append("enum ApprovalRiskyNames is not declared in \(matcherPath) — the lock would be vacuous")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theGateAloneCallsTheMatcherOnce() throws {
        let sources = try ApprovalForwardingPolicyTests.sources()
        #expect(Self.callerFailures(sources).isEmpty, "\(Self.callerFailures(sources))")
        #expect(sources.contains { $0.name == Self.matcherPath }, "vacuity: the matcher's file is read, by path")
        #expect(sources.contains { $0.name.hasPrefix("ios/NapCatPhone/NapCatPhone/") }, "vacuity: the phone app is read")
        #expect(sources.contains { $0.name == "Sources/NapCat/ApprovalIntake.swift" }, "vacuity: the app is read")
        let gate = ApprovalChannelStructureTests.text(ApprovalForwardingPolicyTests.gatePath, in: sources)
        #expect(ApprovalChannelStructureTests.count(ApprovalClassificationTests.matcherCall, in: gate) == 1, "vacuity: the one call")
        let call = "\nlet zz = ApprovalRiskyNames.kinds(in: [])\n"
        let gatePath = ApprovalForwardingPolicyTests.gatePath
        let mutants: [(String, Sources)] = [
            ("a second call in the gate", ApprovalForwardingPolicyTests.mutate(sources, gatePath) { $0 + call }),
            ("a second call in the gate, over lines", ApprovalForwardingPolicyTests.mutate(sources, gatePath) {
                $0.replacingOccurrences(of: ApprovalClassificationTests.matcherCall, with: ApprovalClassificationTests.matcherCall
                                        + "\n            let zz = ApprovalRiskyNames\n                .kinds(\n                    in: [])") }),
            ("a second call in the gate, through the one line", ApprovalForwardingPolicyTests.mutate(sources, gatePath) {
                $0.replacingOccurrences(of: ApprovalClassificationTests.matcherCall, with: ApprovalClassificationTests.matcherCall
                                        + "; let zz = kinds(in: [])") }),
            ("the gate's call dropped", ApprovalForwardingPolicyTests.mutate(sources, gatePath) {
                $0.replacingOccurrences(of: ApprovalClassificationTests.matcherCall, with: "let named: Set<Int> = []") }),
            ("an alias in the matcher's file", ApprovalForwardingPolicyTests.mutate(sources, Self.matcherPath) {
                $0 + "\ntypealias ZZNames = ApprovalRiskyNames\n" }),
            ("an alias in the gate", ApprovalForwardingPolicyTests.mutate(sources, gatePath) {
                $0 + "\ntypealias ZZNames = NapCatWire.ApprovalRiskyNames\n" }),
            ("the intake calls it", ApprovalForwardingPolicyTests.mutate(sources, ApprovalForwardingPolicyTests.intakePath) { $0 + call }),
            ("the floor calls it", ApprovalForwardingPolicyTests.mutate(sources, "Sources/NapCatWire/ApprovalFloor.swift") { $0 + call }),
            ("the seam names it, module-qualified", ApprovalForwardingPolicyTests.mutate(sources, "Sources/NapCatSeam/SeamSocket.swift") {
                $0 + "\nlet zz = NapCatWire . ApprovalRiskyNames.self\n" }),
            ("the channel names it behind backticks", ApprovalForwardingPolicyTests.mutate(sources, "Sources/NapCatChannel/ChannelRelay.swift") {
                $0 + "\nlet zz = `ApprovalRiskyNames`.kinds(in: [])\n" }),
            ("the phone names it", ApprovalForwardingPolicyTests.mutate(sources, "ios/NapCatPhone/NapCatPhone/Model/RequestInbox.swift") {
                $0 + call }),
            ("a namesake in the app", sources + [(name: "Sources/NapCat/" + Self.matcherFile, text: call)]),
            ("a namesake in the seam", sources + [(name: "Sources/NapCatSeam/" + Self.matcherFile, text: call)]),
            ("the declaration renamed", ApprovalForwardingPolicyTests.mutate(sources, Self.matcherPath) {
                $0.replacingOccurrences(of: "enum ApprovalRiskyNames {", with: "enum ApprovalRiskyWords {") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.callerFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Controls: a comment, and identifiers that only contain its name, are not callers.
        let controls = ApprovalForwardingPolicyTests.mutate(sources, ApprovalForwardingPolicyTests.intakePath) {
            $0 + LidGuardStructureTests.codeOnly("\n// A later slice hands ApprovalRiskyNames the prompt's strings.\n")
                + "\nlet zzApprovalRiskyNames = 1, approvalRiskyNamesNote = 2, ApprovalRiskyNamesCount = 3\n"
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.callerFailures(controls).isEmpty, "controls: \(Self.callerFailures(controls))")
    }
}
