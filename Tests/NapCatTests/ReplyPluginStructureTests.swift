// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
@testable import NapCat
import NapCatLink
@testable import NapCatWire
import Testing

/// F4 replies: the plugin's folder and the module's committed text. The
/// folder holds four files and no other; the three manifests and the
/// module's bytes are pinned; the module registers what it registers, calls
/// what it calls and shows what it shows from closed lists; and each value it
/// shares with the app equals the app's own. Each lock on the text fails on
/// changed lines of its own. How the module behaves is `ReplyPluginModTests`.
@Suite struct ReplyPluginStructureTests {
    typealias Plugin = ReplyPluginHarness
    typealias Fixed = ReplyPluginHarness.Fixed

    static let marketplaceFolder = "Resources/claude"

    /// The SHA-256 of the module's committed bytes: what these tests load is
    /// what is committed.
    static let moduleDigestPin = "1f4484a772d23335e9251251e2cc0844044c352b565fd45b105b3718ced9a1eb"
    /// The plugin's version, three numbers. Written here once.
    static let pluginVersionPin = "1.0.0"
    static let pluginName = ReplyPluginHarness.Event.ownName
    static let marketplaceName = "napcat-app"
    /// How soon after the submission its turn has to begin.
    static let startWindowPin: Duration = .milliseconds(600)
    /// The line with the versions the plugin refuses although they are higher.
    static let refusedVersionsLine = "const REFUSED_VERSIONS = [];"

    static func url(_ path: String) -> URL { LidGuardStructureTests.repoRoot().appendingPathComponent(path) }
    static func read(_ path: String) throws -> String { try String(contentsOf: url(path), encoding: .utf8) }

    // MARK: - The folder

    static let files = [
        ".claude-plugin/marketplace.json", "plugins/napcat/.claude-plugin/plugin.json", "plugins/napcat/hooks/hooks.json",
        "plugins/napcat/hooks/register.js",
    ]

    /// Everything under a folder that is not a folder, by its path in it. An
    /// entry that is no regular file is listed as such.
    static func listing(_ folder: URL) throws -> [String] {
        let walker = try #require(FileManager.default.enumerator(atPath: folder.path))
        var found: [String] = []
        for case let path as String in walker {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(path).path)
            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory?: continue
            case .typeRegular?: found.append(path)
            default: found.append("not a file: " + path)
            }
        }
        return found.sorted()
    }

    @Test func theFolderHoldsItsFourFilesAndNoOther() throws {
        let folder: URL = Self.url(Self.marketplaceFolder)
        #expect(try Self.listing(folder) == Self.files)
        // A fifth file is seen, a hidden one and a link too.
        let copy: URL = FileManager.default.temporaryDirectory.appendingPathComponent("reply-plugin-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: folder, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        #expect(try Self.listing(copy) == Self.files)
        for (name, seen) in [("plugins/napcat/package.json", "plugins/napcat/package.json"), (".hidden", ".hidden")] {
            let fifth: URL = copy.appendingPathComponent(name)
            try Data().write(to: fifth)
            #expect(try Self.listing(copy) == (Self.files + [seen]).sorted(), "\(name)")
            try FileManager.default.removeItem(at: fifth)
        }
        try FileManager.default.createSymbolicLink(at: copy.appendingPathComponent("link"), withDestinationURL: folder)
        #expect(try Self.listing(copy) == (Self.files + ["not a file: link"]).sorted())
    }

    @Test func theManifestsAreAsPinned() throws {
        let description = "Takes replies for an idle Claude Code session from NapCat's local link."
        let marketplace = """
            {
              "name": "\(Self.marketplaceName)",
              "description": "The Claude Code plugin that comes with NapCat.",
              "owner": {
                "name": "NapCat"
              },
              "plugins": [
                {
                  "name": "\(Self.pluginName)",
                  "source": "./plugins/napcat",
                  "description": "\(description)"
                }
              ]
            }

            """
        let plugin = """
            {
              "name": "\(Self.pluginName)",
              "version": "\(Self.pluginVersionPin)",
              "description": "\(description)",
              "author": {
                "name": "NapCat"
              }
            }

            """
        let hooks = """
            {
              "modules": ["./register.js"]
            }

            """
        #expect(try Self.read(Self.marketplaceFolder + "/" + Self.files[0]) == marketplace)
        #expect(try Self.read(Self.marketplaceFolder + "/" + Self.files[1]) == plugin)
        #expect(try Self.read(Self.marketplaceFolder + "/" + Self.files[2]) == hooks)
        #expect(Self.hits("^[0-9]+\\.[0-9]+\\.[0-9]+$", in: Self.pluginVersionPin).count == 1)
        // The hooks file names the module and nothing else.
        let read = try JSONSerialization.jsonObject(with: Data(hooks.utf8)) as? [String: [String]]
        #expect(read == ["modules": ["./register.js"]])
    }

    @Test func theModulesBytesAreAsPinned() throws {
        let bytes: Data = try Data(contentsOf: Self.url(Plugin.modulePath))
        let digest: String = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.moduleDigestPin)
    }

    // MARK: - The text

    static func hits(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return ["<bad pattern \(pattern)>"] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: match.numberOfRanges > 1 ? 1 : 0), in: text).map { String(text[$0]) }
        }
    }

    static func count(_ part: String, in text: String) -> Int { text.components(separatedBy: part).count - 1 }

    /// The text without its comment lines.
    static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.drop(while: { $0 == " " }).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// One function's text, from its first line to its closing brace.
    static func function(_ name: String, in text: String) -> String {
        guard let start = text.range(of: "function " + name + "("), let end = text.range(of: "\n}\n", range: start.upperBound..<text.endIndex) else {
            return "<no \(name)>"
        }
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// The registrations, as the module writes them.
    static let registrations = [
        "on('session.start', onSessionStart);",
        "on('session.load', onSessionLoad).catch(passOn);",
        "on('session.state', onSessionState);",
        "on('session.stop', onSessionStop);",
        "on('session.end', onSessionEnd);",
        "on('session.receive', onSessionReceive).catch(passOn);",
        "on('turn.start', onTurnStart).catch(onTurnStartFailed);",
        "on('turn.complete', onTurnComplete);",
        "on('prompt.submit', onPromptSubmit).catch(passOn);",
        "on('command.run', onCommandRun).catch(onCommandRunFailed);",
        "on('classic.UserPromptSubmit', onUserPrompt).catch(onUserPromptFailed);",
    ]

    /// Every name the module may take from `$`.
    static let calls: Set<String> = [
        "$.env.get", "$.fs.exists", "$.process.open", "$.process.send", "$.process.read", "$.process.close", "$.prompt.submit",
        "$.session.surfaces", "$.session.info", "$.session.id", "$.session.version", "$.ui.log", "$.turn.abort", "$.plugin.root",
    ]

    /// Every quoted text of the module, each once.
    static let literals: Set<String> = {
        var all: Set<String> = [
            "use strict", Plugin.pluginRoot, Plugin.helperPath, Plugin.armedFile, pluginName,
            // Words of the language and of Claude Code's own values.
            "", ".", "/", "\\\\u", "0", "\\x00", "\\n", "string", "object", "HOME", "idle", "busy", "terminal", "stdout", "plugin",
            "answer", "aborted",
            // The lines, or the parts one is put together from.
            "{\"frame\":\"hello\",\"v\":", ",\"kind\":\"terminal\",\"session\":\"", "\",\"claude\":\"", "\"}", "}",
            "{\"frame\":\"tail\",\"text\":", "{\"frame\":\"notReady\",\"slot\":", "{\"frame\":\"ready\",\"slot\":", ",\"session\":\"",
            "{\"frame\":\"result\",\"slot\":", ",\"outcome\":\"dropped\",\"reason\":\"", ",\"outcome\":\"started\"}",
            "{\"frame\":\"trip\",\"code\":\"", "{\"frame\":\"turnEnd\",\"session\":\"",
            // The frames it takes.
            "tail?", "prepare", "commit", "cancel",
        ]
        for kind in [ReplyFrames.Kind.state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end] {
            all.insert("{\"frame\":\"" + kind.token + "\"}")
        }
        all.formUnion(ReplyFrames.TripCode.allCases.map(\.token))
        all.formUnion(ReplyFrames.DropReason.allCases.map(\.token))
        all.formUnion(ReplyPluginModTests.everyEvent.map(\.name))
        all.formUnion(Fixed.logged)
        all.formUnion([Fixed.block, Fixed.inPlace])
        return all
    }()

    static let cancelSites = [
        "cancelTurn(watch, turn, () => $.turn.abort({ turnId: e.turnId }));",
        "cancelTurn(watch, turn, () => $.turn.abort({ turnId: turn.id }));",
        "cancelTurn(watch, turn, () => $.turn.abort({ turnId: e.turnId }));",
    ]

    /// Every place that takes something from `$` without calling it there and
    /// then: Claude Code loads a module only when each name of `$` is called
    /// where it stands. The plugin's own folder is the one value read.
    static func uncalled(_ code: String) -> [String] {
        hits("\\$\\??\\.(?!plugin\\.root\\b(?!\\.)|[A-Za-z]+\\.[A-Za-z]+\\().*$", in: code)
            + hits("[^A-Za-z(, ]\\$[^.,)/]|= \\$[^.]|\\$\\[", in: code)
    }

    /// What is wrong with a module text, one code for each lock.
    static func faults(_ text: String) -> Set<String> {
        var found: Set<String> = []
        func hold(_ code: String, _ isHeld: Bool) { if !isHeld { found.insert(code) } }
        let code: String = Self.code(text)

        hold("ascii", text.utf8.allSatisfy { $0 == 0x0A || ($0 >= 0x20 && $0 <= 0x7E) })
        hold("directive", code.hasPrefix("'use strict';\n"))
        hold("export", count("export", in: text) == 1 && count("\nexport function register(on) {\n", in: text) == 1)
        hold("import", hits("\\bimport\\b", in: text).isEmpty)
        hold("throw", count("throw", in: text) == 0)
        hold("console", count("console", in: text) == 0)
        hold("backtick", count("`", in: text) == 0)
        hold("step", count("turn.step", in: text) == 0)

        // What it registers, and nothing after it.
        let body: String = function("register", in: text)
        let lines: [String] = body.split(separator: "\n").dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        hold("registrations", lines == registrations && hits("\\bon\\(", in: code).count == registrations.count)
        hold("one classic", count("'classic.", in: code) == 1)
        hold("pass on", function("passOn", in: text) == "function passOn($, e, next) {\n  return next(e);\n}\n")

        // What it calls. Comments count: a name in one is a name in the file.
        hold("calls", Set(hits("\\$\\.[A-Za-z]+(?:\\.[A-Za-z]+)*", in: text)) == calls)
        hold("$ as a value", uncalled(code).isEmpty)
        hold("home", hits("\\$\\.env\\.get\\([^)]*\\)", in: code) == ["$.env.get('HOME')"])
        hold("helper", hits("\\$\\.process\\.open\\(.*\\)", in: code) == ["$.process.open({ argv: [HELPER] })"])
        hold("submit", hits("\\$\\.prompt\\.submit.*", in: code) == ["$.prompt.submit({ text: text, asUser: true }))"])
        let takers: [String] = hits("^(?:async )?function [A-Za-z]+\\(\\$[,)]", in: text)
        hold("takers", takers.count == hits("function *[A-Za-z]* *\\(\\$", in: code).count
            && hits("^ +.*function\\b.*$", in: code).isEmpty
            && hits("\\(\\$[^)]*\\) =>|\\$ =>", in: code).isEmpty
            && (text.range(of: "export").map { hits("function", in: String(text[$0.upperBound...])).count == 1 } ?? false))

        // What it cancels, and that a refusal is handled.
        hold("cancel sites", hits("^ *(.*\\$\\.turn\\.abort\\(.*)$", in: code).map { $0.replacingOccurrences(of: "if (!turn.isCancelled) ", with: "") }
            == cancelSites && count("$.turn.abort", in: code) == 3)
        hold("cancel ids", count("id: e.turnId, text: e.text,", in: code) == 1 && hits("\\bid: ", in: code).count == 1)
        let cancel: String = function("cancelTurn", in: text)
        hold("cancel refused", count("Promise.resolve(abort()).then(undefined, () => {\n      turn.isRefused = true;\n    });", in: cancel) == 1
            && count("abort()", in: code) == 1)

        // What it answers.
        hold("drop answer", hits("\\bdrop\\b", in: code) == ["drop"] && count("entry.drop !== undefined", in: code) == 1)
        hold("consumed answer", count("consumed", in: text) == 0)
        hold("block answer", count("block", in: code) == 2 && count("return { block: \"" + Fixed.block + "\" };", in: code) == 2)
        hold("in place", count("isTextDisplayOnly", in: code) == 1
            && count("return { text: \"" + Fixed.inPlace + "\", isTextDisplayOnly: true };", in: code) == 1)
        hold("waits", hits("\\basync function ([A-Za-z]+)", in: code) == ["readFacts", "openLink", "readLink"]
            && count("async", in: code) == 3
            && !(function("onUserPrompt", in: text) + function("onUserPromptFailed", in: text)).contains("await"))

        // What it shows and says.
        let shown: [String] = hits("ui\\.log[^\\n]*", in: text)
        hold("shown", shown.allSatisfy { line in Fixed.logged.contains { line.hasPrefix("ui.log(\"" + $0 + "\")") } }
            && count("ui.log", in: text) == count("$.ui.log(\"", in: text) && shown.count == Fixed.logged.count)
        let quoted: [String] = hits("'(?:[^'\\\\\\n]|\\\\.)*'|\"(?:[^\"\\\\\\n]|\\\\.)*\"", in: code)
        hold("literals", Set(quoted.map { String($0.dropFirst().dropLast()) }) == literals)

        // Its values, each on one line.
        hold("refused versions", count(refusedVersionsLine, in: text) == 1 && count("REFUSED_VERSIONS =", in: text) == 1)
        return found
    }

    @Test func theModulesTextHoldsItsLocks() throws {
        let faults: [String] = try Self.faults(Plugin.source()).sorted()
        #expect(faults.isEmpty, "\(faults)")
    }

    @Test func eachLockSeesALineOfItsOwn() throws {
        let text: String = try Plugin.source()
        typealias Canary = (label: String, find: String, put: String, lock: String)
        let delivered = "$.ui.log(\"" + Fixed.delivered + "\")"
        let block = "{ block: \"" + Fixed.block + "\" }"
        let head = "// ---- what is kept, in memory only ----\n"
        let end = "\nexport function register(on) {\n"
        let facts = "  const home = await $.env.get('HOME');\n"
        let canaries: [Canary] = [
            ("a letter outside ASCII", head, head + "// \u{E9}\n", "ascii"),
            ("no directive", "'use strict';\n", "", "directive"),
            ("a line before the directive", "'use strict';\n", "let first = 0;\n'use strict';\n", "directive"),
            ("the word in a comment", head, head + "// export\n", "export"),
            ("a second one", end, "\nexport const other = 1;" + end, "export"),
            ("an import", head, head + "import { a } from './a.js';\n", "import"),
            ("a throw", head, head + "function stop() { throw 1; }\n", "throw"),
            ("the console", head, head + "// console\n", "console"),
            ("a backtick", head, head + "const mark = `a`;\n", "backtick"),
            ("a step hook", "  on('turn.complete', onTurnComplete);\n", "  on('turn.complete', onTurnComplete);\n  on('turn.step', passOn);\n", "step"),
            ("an event less", "  on('session.stop', onSessionStop);\n", "", "registrations"),
            ("an event twice", "  on('session.stop', onSessionStop);\n", "  on('session.stop', onSessionStop);\n  on('session.stop', onSessionStop);\n",
             "registrations"),
            ("a matcher", "on('session.stop', onSessionStop)", "on('session.stop', {}, onSessionStop)", "registrations"),
            ("no handler for a failure", "onUserPrompt).catch(onUserPromptFailed)", "onUserPrompt)", "registrations"),
            ("another handler for one", "onSessionLoad).catch(passOn)", "onSessionLoad).catch(onSessionLoad)", "registrations"),
            ("a second classic event", end, "\nfunction more(on) {\n  on('classic.Stop', passOn);\n}\n" + end, "one classic"),
            ("a handler that answers", "function passOn($, e, next) {\n  return next(e);", "function passOn($, e, next) {\n  return {};", "pass on"),
            ("another call", "nothing();\n  }\n}\n\n// A text as", "nothing($.clock.now());\n  }\n}\n\n// A text as", "calls"),
            ("another call, in a comment", head, head + "// $.tool.register\n", "calls"),
            ("a part of $ kept", head, head + "const ui = $['ui'];\n", "$ as a value"),
            ("the cancel's type asked for", facts, "  if (typeof $.turn.abort !== 'function') return null;\n" + facts, "$ as a value"),
            ("the cancel looked for by name", facts, "  if (!('abort' in $.turn)) return null;\n" + facts, "$ as a value"),
            ("the cancel looked for in what may be missing", facts, "  if (!$.turn?.abort) return null;\n" + facts, "$ as a value"),
            ("the cancel compared", facts, "  if ($.turn.abort === undefined) return null;\n" + facts, "$ as a value"),
            ("another variable", "$.env.get('HOME')", "$.env.get('USER')", "home"),
            ("a second argument for the helper", "argv: [HELPER]", "argv: [HELPER, '-v']", "helper"),
            ("a folder for the helper", "{ argv: [HELPER] }", "{ argv: [HELPER], cwd: '/' }", "helper"),
            ("a second submit", "  prepared = null;\n  submitted.add(slot);",
             "  $.prompt.submit({ text: text, asUser: true });\n  submitted.add(slot);", "submit"),
            ("another member in the submit", "asUser: true }))", "asUser: true, wait: false }))", "submit"),
            ("a function with $ inside another", "  prepared = null;\n  submitted.add(slot);",
             "  function again($) {\n  }\n  submitted.add(slot);", "takers"),
            ("an arrow with $", head, head + "const read = ($) => 1;\n", "takers"),
            ("a function with $ after the last one", "onUserPromptFailed);\n}\n", "onUserPromptFailed);\n}\nfunction after($) {\n}\n", "takers"),
            ("a cancel elsewhere", "function noteHeard() {", "function noteHeard($) {\n  $.turn.abort({ turnId: 'x' });", "cancel sites"),
            ("a cancel of a fixed turn", "$.turn.abort({ turnId: turn.id })", "$.turn.abort({ turnId: 'turn-1' })", "cancel sites"),
            ("an ID from elsewhere", "id: e.turnId, text: e.text,", "id: 'turn-1', text: e.text,", "cancel ids"),
            ("a refusal not handled", "Promise.resolve(abort()).then(undefined, () => {\n      turn.isRefused = true;\n    });", "Promise.resolve(abort());",
             "cancel refused"),
            ("a drop answered", "  return next(e);\n}\n\nexport", "  return { drop: 'x' };\n}\n\nexport", "drop answer"),
            ("a consumed answered", "  return next(e);\n}\n\nexport", "  return { consumed: true };\n}\n\nexport", "consumed answer"),
            ("a third refusal", "  return next(e);\n}\n\nexport", "  return " + block + ";\n}\n\nexport", "block answer"),
            ("a second member in the refusal", "return " + block + ";\n}\n\n// The hook above failed: a watched",
             "return " + block.replacingOccurrences(of: " }", with: ", suppressOriginalPrompt: true }") + ";\n}\n\n// The hook above failed: a watched",
             "block answer"),
            ("the reply in the text in place", Fixed.inPlace + "\"", Fixed.inPlace + "\" + e.command", "in place"),
            ("a hook that waits", "function onSessionStop(", "async function onSessionStop(", "waits"),
            ("a prompt hook that waits", "  noteRefused($, watch);\n  return", "  await null;\n  noteRefused($, watch);\n  return", "waits"),
            ("a line by its name", delivered, "$.ui.log(TEXT)", "shown"),
            ("a second argument", delivered, "$.ui.log(\"" + Fixed.delivered + "\", text)", "shown"),
            ("a line put together", delivered, "$.ui.log(\"" + Fixed.delivered + "\" + text)", "shown"),
            ("another text", delivered, "$.ui.log(\"Another text.\")", "shown"),
            ("the call kept", delivered, "$.ui.log", "shown"),
            ("another code", "trip($, 'late');\n    return;", "trip($, 'other');\n    return;", "literals"),
            ("another line", "'{\"frame\":\"local\"}'", "'{\"frame\":\"local\",\"text\":\"x\"}'", "literals"),
            ("the list twice", Self.refusedVersionsLine, Self.refusedVersionsLine + "\n// " + Self.refusedVersionsLine, "refused versions"),
            ("a version in the list", Self.refusedVersionsLine, "const REFUSED_VERSIONS = [[9, 9, 9]];", "refused versions"),
        ]
        var seen: Set<String> = []
        for canary in canaries {
            let place: Range<String.Index> = try #require(text.range(of: canary.find), "\(canary.label): no place for it")
            let found: Set<String> = Self.faults(text.replacingCharacters(in: place, with: canary.put))
            #expect(found.contains(canary.lock), "\(canary.label): \(found.sorted())")
            seen.insert(canary.lock)
        }
        let locks: Set<String> = [
            "ascii", "directive", "export", "import", "throw", "console", "backtick", "step", "registrations", "one classic", "pass on", "calls",
            "$ as a value", "home", "helper", "submit", "takers", "cancel sites", "cancel ids", "cancel refused", "drop answer", "consumed answer",
            "block answer", "in place", "waits", "shown", "literals", "refused versions",
        ]
        #expect(seen == locks, "every lock has one: \(locks.symmetricDifference(seen).sorted())")
    }

    // MARK: - The values it shares

    static func constant(_ name: String, in text: String) throws -> String {
        let found: [String] = hits("^const " + name + " = (.*);$", in: text)
        try #require(found.count == 1, "\(name) is written once, not \(found.count) times")
        return found[0]
    }

    static func milliseconds(_ duration: Duration) -> Int64 { duration / .milliseconds(1) == 0 ? 0 : Int64(duration / .milliseconds(1)) }

    @Test func eachSharedValueEqualsItsDefinition() throws {
        let text: String = try Plugin.source()
        func value(_ name: String) throws -> String { try Self.constant(name, in: text) }
        #expect(try value("PLUGIN_ROOT") == "'" + Plugin.pluginRoot + "'")
        #expect(try value("HELPER") == "'" + Plugin.helperPath + "'")
        #expect(try value("ARMED_FILE") == "'" + Plugin.armedFile + "'")
        // The link's own places: the folder, the helper and the armed file.
        #expect(try value("PLUGIN_ROOT") == "'" + LinkPaths.pluginRoot + "'")
        #expect(try value("HELPER") == "'" + LinkPaths.helper + "'")
        #expect(try value("ARMED_FILE") == "'" + LinkPaths.armedFileRelativePath + "'")
        #expect(LinkPaths.pluginRoot == LinkPaths.marketplaceRoot + "/plugins/" + Self.pluginName)

        // The names, as the manifests give them.
        struct Named: Decodable {
            let name: String
            let plugins: [Entry]?
            struct Entry: Decodable { let name: String, source: String }
        }
        let marketplace = try JSONDecoder().decode(Named.self, from: Data(contentsOf: Self.url(Self.marketplaceFolder + "/" + Self.files[0])))
        let plugin = try JSONDecoder().decode(Named.self, from: Data(contentsOf: Self.url(Self.marketplaceFolder + "/" + Self.files[1])))
        #expect(marketplace.name == Self.marketplaceName && marketplace.plugins?.count == 1)
        #expect(plugin.name == marketplace.plugins?.first?.name)
        #expect(try value("PLUGIN_NAME") == "'" + plugin.name + "'")
        #expect(Plugin.pluginRoot.hasSuffix("/claude/" + (marketplace.plugins?.first?.source.dropFirst(2) ?? "?")))

        // The wire's.
        #expect(try value("PROTOCOL_VERSION") == String(ReplyFrames.protocolVersion))
        #expect(try value("MIN_SESSION_ID") == String(ReplyFrames.minSessionByteCount))
        #expect(try value("MAX_SESSION_ID") == String(ReplyFrames.maxSessionByteCount))
        #expect(try value("MAX_VERSION_PART") == String(ReplyFrames.maxVersionPart))
        #expect(try value("TAIL_UNITS") == String(ReplyFrames.maxTailTextByteCount / 3), "three bytes for each unit at most")
        #expect(Self.hits("\\.length > ([0-9]+)", in: text) == [String(ReplyFrames.longestEscapedLine)], "the longest line, once")
        let codes: Set<String> = Set(Self.hits("\\btrip\\(\\$, '([a-z]+)'\\)", in: text))
        #expect(codes == Set(ReplyFrames.TripCode.allCases.map(\.token)))
        let reasons: Set<String> = Set(Self.hits("return '([A-Za-z]+)';", in: Self.function("reasonAgainst", in: text))
            + Self.hits("noteDropped\\(\\$, watch, '([a-z]+)'\\)", in: text))
        #expect(reasons == Set(ReplyFrames.DropReason.allCases.map(\.token)))

        // The host's clock and version.
        #expect(try value("READY_WINDOW_MS") == String(Self.milliseconds(ReplyClock.readyWindow)))
        #expect(Double(Self.milliseconds(ReplyClock.readyWindow)) == Plugin.readyWindow)
        #expect(try value("START_WINDOW_MS") == String(Self.milliseconds(Self.startWindowPin)))
        #expect(Double(Self.milliseconds(Self.startWindowPin)) == Plugin.startWindow)
        #expect(Self.startWindowPin >= .milliseconds(300) && Self.startWindowPin <= .milliseconds(1_000))
        #expect(Self.startWindowPin < ReplyClock.startWindow)
        let lowest: String = "[" + ReplyLinkHost.lowestVersion.map(String.init).joined(separator: ", ") + "]"
        #expect(try value("LOWEST_VERSION") == lowest)
        #expect(ReplyLinkHost.lowestVersion == ReplyLinkHostTests.lowestVersionPin)
        #expect(Self.count(String(ReplyLinkHost.lowestVersion[2]), in: text) == 1, "written once")
        #expect(try value("REFUSED_VERSIONS") == "[]" && ReplyLinkHost.refusedVersions.isEmpty)
    }

    // MARK: - Only the install script registers it

    /// What a file would hold to put a plugin into Claude Code.
    static let registering = ["marketplace add", "plugin install", "extraKnownMarketplaces", "enabledPlugins", "--plugin-dir", "CLAUDE_CODE_PLUGIN"]
    /// The files that may hold one: the install script.
    static let mayRegister: [String] = ["scripts/install-claude-plugin.sh"]

    static func registers(_ text: String) -> Bool { registering.contains { text.contains($0) } }

    /// One file puts the plugin into Claude Code, the install script:
    /// neither the build, nor the app, nor another script, nor a workflow
    /// holds such a word.
    @Test func onlyTheInstallScriptRegistersThePlugin() throws {
        var found: [String] = []
        var read = 0
        if try Self.registers(Self.read("Makefile")) { found.append("Makefile") }
        for folder in ["Sources", "Resources", "scripts", ".github"] {
            for path in try Self.listing(Self.url(folder)) {
                guard let text = try? Self.read(folder + "/" + path) else { continue }
                read += 1
                if Self.registers(text) { found.append(folder + "/" + path) }
            }
        }
        #expect(found == Self.mayRegister)
        #expect(read > 100, "vacuity: \(read) files read")
        #expect(Self.registers("claude plugin marketplace add /Users/someone/folder") && !Self.registers("claude --version"))
    }
}
