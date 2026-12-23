// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
@testable import NapCat
@testable import NapCatWire
import Testing

/// F4 replies: the plugin inside Claude Code, as its committed file behaves
/// in a JavaScriptCore context (`ReplyPluginHarness`). When it opens its
/// link and what it tells it; when it takes a reply and how it submits it;
/// and the watch that follows: which start counts as the reply's own, what
/// is reported as not confirmed, what is refused at the prompt hook and what
/// is cancelled. Every test ends with the harness's closing check.
@Suite struct ReplyPluginModTests {
    typealias Plugin = ReplyPluginHarness
    typealias Event = ReplyPluginHarness.Event
    typealias Fixed = ReplyPluginHarness.Fixed

    // MARK: - Fixtures

    /// A reply with a letter outside ASCII, a line break, and a space and a
    /// line break at its edges.
    static let reply = " go on\nwith the na\u{EF}ve one\n"
    static let otherText = "typed words"
    static let onTime = Plugin.startWindow
    static let tooLate = Plugin.startWindow + 1

    static func slot(_ number: UInt8) -> ReplyFrames.Slot {
        ReplyFrames.Slot([UInt8](repeating: number, count: 16))!
    }

    static let first = slot(0x11)
    static let second = slot(0x22)
    static let third = slot(0x33)

    /// The lines as the wire's own writer writes them.
    enum Line {
        static func written(_ frame: ReplyFrame) -> String { ReplyFrames.line(frame, form: .escaped) }

        static let state = written(.state)
        static let busy = written(.busy)
        static let local = written(.local)
        static let command = written(.command)
        static let stop = written(.stop)
        static let load = written(.conversationSwap)
        static let receive = written(.receive)
        static let end = written(.end)

        static func session(_ id: String) -> ReplyFrames.SessionID { ReplyFrames.SessionID(Array(id.utf8))! }
        static func turnEnd(_ id: String = Plugin.session) -> String { written(.turnEnd(session: session(id))) }
        static func ready(_ slot: ReplyFrames.Slot, _ id: String = Plugin.session) -> String {
            written(.ready(slot: slot, session: session(id)))
        }
        static func notReady(_ slot: ReplyFrames.Slot) -> String { written(.notReady(slot: slot)) }
        static func started(_ slot: ReplyFrames.Slot) -> String { written(.result(slot: slot, dropped: nil)) }
        static func dropped(_ slot: ReplyFrames.Slot, _ reason: ReplyFrames.DropReason) -> String {
            written(.result(slot: slot, dropped: reason))
        }
        static func trip(_ code: ReplyFrames.TripCode) -> String { written(.trip(code)) }
        static func tail(_ text: String) -> String { written(.tail(ReplyFrames.TailText(Array(text.utf8))!)) }
        static func hello(_ id: String = Plugin.session, _ version: [Int] = ReplyLinkHost.lowestVersion) -> String {
            let claude = ReplyFrames.ClaudeVersion(major: version[0], minor: version[1], patch: version[2])!
            return written(.hello(ReplyFrames.Hello(kind: .terminal, session: session(id), claude: claude)))
        }

        // The helper's side.
        static let tailRequest = written(.tailRequest)
        static let bye = written(.bye)
        static func prepare(_ slot: ReplyFrames.Slot) -> String {
            written(.prepare(slot: slot, digest: ReplyFrames.Digest([UInt8](repeating: 7, count: 32))!))
        }
        static func commit(_ slot: ReplyFrames.Slot, _ text: String = ReplyPluginModTests.reply) -> String {
            written(.replyText(slot: slot, text: ReplyFrames.ReplyText(Array(text.utf8))!))
        }
        static func cancel(_ slot: ReplyFrames.Slot) -> String { written(.cancel(slot: slot)) }
    }

    /// The trip line as the record shows it.
    static let tripShown = "log " + Fixed.trip
    static let deliveredShown = "log " + Fixed.delivered
    static func tripped(_ code: ReplyFrames.TripCode) -> [String] { [Line.trip(code), tripShown] }
    static let passed = ["next", "return"]

    /// The story of a start that is cancelled as it begins and passed on, with these lines after the cancel.
    static func cancelledStart(_ turn: String, _ lines: [String]) -> [String] {
        var story: [String] = ["cancel " + turn]
        story += lines
        story.append(Line.busy)
        story += passed
        return story
    }

    /// Runs a test on one module and ends it with the closing check.
    static func plugin(substitute: (find: String, put: String)? = nil, sourceLocation: SourceLocation = #_sourceLocation,
                       _ body: (Plugin) throws -> Void) throws {
        let plugin: Plugin = try Plugin(substitute: substitute)
        try body(plugin)
        let faults: [String] = plugin.closingFaults()
        #expect(faults.isEmpty, "\(faults.prefix(5))", sourceLocation: sourceLocation)
    }

    /// Every event the plugin registers for.
    static var everyEvent: [Event] {
        [.sessionStart, .load, .state("busy"), .stop, .end, .receive, .turnStart(otherText), .turnComplete(), .prompt(), .command(),
         .hearing(otherText)]
    }

    // MARK: - The file and the folder

    @Test func theModuleListensToElevenEventsOnceEach() throws {
        try Self.plugin { plugin in
            let names: [String] = Self.everyEvent.map(\.name)
            #expect(Set(names).count == 11)
            #expect(plugin.registrations.sorted() == names.map { $0 + "/2" }.sorted(), "each once, with no matcher")
            #expect(plugin.catches.sorted() == ["classic.UserPromptSubmit", "command.run", "prompt.submit", "session.load",
                                                "session.receive", "turn.start"])
        }
    }

    @Test func itActsFromItsOwnFolder() throws {
        try Self.plugin { plugin in
            plugin.hear(.sessionStart)
            #expect(plugin.opened == 1)
            #expect(plugin.lines() == [Line.hello()])
            #expect(plugin.rootReads == 1)
            plugin.hear(.stop)
            #expect(plugin.rootReads == 1, "read once")
        }
    }

    @Test func fromAnyOtherFolderEveryEventOnlyGoesOn() throws {
        let folders: [(String, (Plugin) -> Void)] = [
            ("the right ending", { $0.root(Plugin.home + Plugin.pluginRoot) }),
            ("a trailing slash", { $0.root(Plugin.pluginRoot + "/") }),
            ("another letter case", { $0.root(Plugin.pluginRoot.lowercased()) }),
            ("missing", { $0.root(nil) }),
            ("a throw", { $0.rootFails() }),
        ]
        for (label, place) in folders {
            try Self.plugin { plugin in
                place(plugin)
                let own: [Event] = [.prompt(origin: Event.own), .command(origin: Event.own)]
                for event in Self.everyEvent + own + [.state("idle")] {
                    let hearing = plugin.hear(event)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(label): \(event.name)")
                    #expect(hearing.story == Self.passed, "\(label): \(event.name): \(hearing.story)")
                }
                for name in plugin.catches {
                    let event: Event = try #require((own + Self.everyEvent).first { $0.name == name })
                    let hearing = plugin.hear(event, failing: .limit)
                    #expect(hearing.isPassedOn && hearing.story == Self.passed, "\(label): \(name), failed")
                }
            }
        }
    }

    // MARK: - Opening the link

    struct Fact {
        let label: String
        let set: (Plugin) -> Void

        init(_ label: String, _ set: @escaping (Plugin) -> Void) {
            self.label = label
            self.set = set
        }
    }

    static let longestID = String(repeating: "s", count: 128)
    static let plainID = "0f8b3c1e-52aa-4c0d-9e77-1b2c3d4e5f60"

    @Test func itOpensOnceWhereEveryFactHolds() throws {
        let facts: [(Fact, String)] = [
            (Fact("the defaults") { _ in }, Plugin.session),
            (Fact("not remote, stated") { $0.value("session.info", ["isHosted": false, "isWorkspaceRemote": false]) }, Plugin.session),
            (Fact("one character") { $0.value("session.id", "s") }, "s"),
            (Fact("the longest") { $0.value("session.id", Self.longestID) }, Self.longestID),
            (Fact("a plain one") { $0.value("session.id", Self.plainID) }, Self.plainID),
        ]
        for (fact, id) in facts {
            #expect(ReplyFrames.SessionID(Array(id.utf8)) != nil, "\(fact.label): the wire takes it")
            for isAtStart in [true, false] {
                let label = "\(fact.label), \(isAtStart ? "at the start" : "at a turn's end")"
                try Self.plugin { plugin in
                    fact.set(plugin)
                    if !isAtStart {
                        plugin.value("fs.exists", false)
                        plugin.hear(.sessionStart)
                        #expect(plugin.opened == 0, "\(label): not armed yet")
                        plugin.value("fs.exists", true)
                    }
                    let before: Int = plugin.count
                    let hearing = plugin.hear(isAtStart ? .sessionStart : .turnComplete())
                    #expect(hearing.isPassedOn, "\(label)")
                    #expect(plugin.opened == 1, "\(label): opened \(plugin.opened)")
                    #expect(plugin.lines(since: before) == [Line.hello(id)], "\(label)")
                    #expect(plugin.calls("session.id", since: before) == 1, "\(label): the ID is read once")
                    #expect(plugin.report().story == [Line.turnEnd(id)] + Self.passed, "\(label)")
                    #expect(plugin.prepare(Self.first) == [Line.ready(Self.first, id)], "\(label)")
                    #expect(plugin.opened == 1 && plugin.calls("session.id", since: before) == 1, "\(label): and never again")
                }
            }
        }
    }

    static var failingFacts: [Fact] {
        var facts: [Fact] = [
            Fact("no armed file") { $0.value("fs.exists", false) },
            Fact("the file's answer missing") { $0.value("fs.exists", $0.nothing) },
            Fact("the file's answer a text") { $0.value("fs.exists", "true") },
            Fact("the file's answer a number") { $0.value("fs.exists", 1) },
            Fact("no home") { $0.value("env.get", $0.nothing) },
            Fact("a home that is a number") { $0.value("env.get", 5) },
            Fact("no surface") { $0.value("session.surfaces", [String]()) },
            Fact("the terminal and another") { $0.value("session.surfaces", ["terminal", "web"]) },
            Fact("another and the terminal") { $0.value("session.surfaces", ["web", "terminal"]) },
            Fact("another surface") { $0.value("session.surfaces", ["web"]) },
            Fact("surfaces that are a text") { $0.value("session.surfaces", "terminal") },
            Fact("surfaces missing") { $0.value("session.surfaces", $0.nothing) },
            Fact("hosted") { $0.value("session.info", ["isHosted": true]) },
            Fact("hosted absent") { $0.value("session.info", [String: Any]()) },
            Fact("hosted the number 0") { $0.value("session.info", ["isHosted": 0 as Int]) },
            Fact("remote") { $0.value("session.info", ["isHosted": false, "isWorkspaceRemote": true]) },
            Fact("remote null") { $0.value("session.info", ["isHosted": false, "isWorkspaceRemote": NSNull()] as [String: Any]) },
            Fact("remote the number 0") { $0.value("session.info", ["isHosted": false, "isWorkspaceRemote": 0 as Int] as [String: Any]) },
            Fact("remote a text") { $0.value("session.info", ["isHosted": false, "isWorkspaceRemote": "false"] as [String: Any]) },
            Fact("an agent") { $0.value("session.info", ["isHosted": false, "agentType": "helper"] as [String: Any]) },
            Fact("an agent with no name") { $0.value("session.info", ["isHosted": false, "agentType": ""] as [String: Any]) },
            Fact("an agent that is null") { $0.value("session.info", ["isHosted": false, "agentType": NSNull()] as [String: Any]) },
            Fact("info null") { $0.value("session.info", NSNull()) },
        ]
        for name in ["env.get", "fs.exists", "session.surfaces", "session.info", "session.id", "session.version"] {
            facts.append(Fact("\(name) rejects") { $0.mode(name, "reject") })
            facts.append(Fact("\(name) throws") { $0.mode(name, "throw") })
        }
        return facts
    }

    /// Session IDs outside the form the lines can carry.
    static let refusedIDs = ["", String(repeating: "s", count: 129), "two words", "a\"quote", "a\\backslash", "a\u{7F}delete", "caf\u{E9}"]

    @Test func itOpensNothingWhereOneFactDoesNotHold() throws {
        var facts: [Fact] = Self.failingFacts
        for id in Self.refusedIDs {
            #expect(ReplyFrames.SessionID(Array(id.utf8)) == nil, "the wire refuses it too")
            facts.append(Fact("the session ID \(id.prefix(12))") { $0.value("session.id", id) })
        }
        facts.append(Fact("a session ID that is a number") { $0.value("session.id", 12) })
        facts.append(Fact("no session ID") { $0.value("session.id", $0.nothing) })
        for fact in facts {
            try Self.plugin { plugin in
                fact.set(plugin)
                for event in [Event.sessionStart, .turnComplete()] {
                    let hearing = plugin.hear(event)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(fact.label)")
                }
                #expect(plugin.calls("process.open") == 0, "\(fact.label): opened")
                #expect(plugin.shown().isEmpty && plugin.lines().isEmpty, "\(fact.label): said something")
                plugin.restoreFacts()
                plugin.hear(.turnComplete())
                #expect(plugin.lines() == [Line.hello()], "\(fact.label): the facts are read again")
            }
        }
        let starts: [(String, Event)] = [
            ("not interactive", Event.sessionStart.with("isInteractive", false)),
            ("not said", Event.sessionStart.without("isInteractive")),
            ("a text", Event.sessionStart.with("isInteractive", "true")),
            ("a number", Event.sessionStart.with("isInteractive", 1 as Int)),
            ("unreadable", Event.sessionStart.failing(at: "isInteractive")),
        ]
        for (label, start) in starts {
            try Self.plugin { plugin in
                for event in [start, .turnComplete()] { #expect(plugin.hear(event).story == Self.passed, "\(label)") }
                #expect(plugin.opened == 0, "\(label)")
                plugin.hear(.sessionStart)
                #expect(plugin.opened == 1, "\(label): and then an interactive one")
            }
        }
        // A session whose start was never heard.
        try Self.plugin { plugin in
            for event in Self.everyEvent where event.name != "session.start" { plugin.hear(event) }
            #expect(plugin.report().story == Self.passed)
            #expect(plugin.opened == 0 && plugin.calls("fs.exists") == 0)
        }
    }

    @Test func itOpensOnlyOnAVersionItKnowsToBeHighEnough() throws {
        let floor: [Int] = ReplyLinkHost.lowestVersion
        #expect(floor == ReplyLinkHostTests.lowestVersionPin)
        let above: [[Int]] = [floor, [floor[0], floor[1], floor[2] + 1], [floor[0], floor[1] + 1, 0], [floor[0] + 1, 0, 0],
                              [floor[0], floor[1], ReplyFrames.maxVersionPart]]
        for version in above {
            try Self.plugin { plugin in
                plugin.value("session.version", ["version": Plugin.version(version)])
                plugin.hear(.sessionStart)
                #expect(plugin.lines() == [Line.hello(Plugin.session, version)], "\(version)")
            }
        }
        // Lower as a number, higher as a text.
        let textual: [Int] = [floor[0], floor[1], 99]
        try #require(textual[2] < floor[2] && Plugin.version(textual) > Plugin.version(floor))
        let text: String = Plugin.version(floor)
        let start = "\(floor[0]).\(floor[1])."
        let refused: [String] = [
            Plugin.version(textual), Plugin.version([floor[0], floor[1], floor[2] - 1]), Plugin.version([floor[0], floor[1] - 1, 9_999]),
            Plugin.version([floor[0] - 1, 9_999, 9_999]), "\(floor[0]).\(floor[1])", text + ".0", "v" + text, text + "-beta", " " + text,
            text + " ", text + "\n", "", "latest", "\(floor[0])..\(floor[2])", start + "0\(floor[2])", start + "+\(floor[2])",
            start + "\(floor[2]).", start + "1e5", start + "\(ReplyFrames.maxVersionPart + 1)", "\(ReplyFrames.maxVersionPart + 1).0.0",
        ]
        var facts: [Fact] = refused.map { version in Fact("version \(version)") { $0.value("session.version", ["version": version]) } }
        facts.append(Fact("a version that is a number") { $0.value("session.version", ["version": 9_999] as [String: Any]) })
        facts.append(Fact("a version that is a list") { $0.value("session.version", ["version": floor]) })
        facts.append(Fact("no version") { $0.value("session.version", [String: Any]()) })
        facts.append(Fact("a null answer") { $0.value("session.version", NSNull()) })
        facts.append(Fact("a version that rejects") { $0.mode("session.version", "reject") })
        facts.append(Fact("a version that throws") { $0.mode("session.version", "throw") })
        for fact in facts {
            try Self.plugin { plugin in
                fact.set(plugin)
                for event in [Event.sessionStart, .turnComplete()] { #expect(plugin.hear(event).isPassedOn, "\(fact.label)") }
                #expect(plugin.calls("process.open") == 0 && plugin.shown().isEmpty, "\(fact.label)")
            }
        }
        // A listed version is refused although it is higher; its neighbours open.
        let listed: [Int] = [floor[0], floor[1], floor[2] + 1]
        let line = ReplyPluginStructureTests.refusedVersionsLine
        let put: String = line.replacingOccurrences(of: "[]", with: "[[\(listed[0]), \(listed[1]), \(listed[2])]]")
        for (version, opened) in [(floor, 1), (listed, 0), ([floor[0], floor[1], floor[2] + 2], 1)] {
            try Self.plugin(substitute: (line, put)) { plugin in
                plugin.value("session.version", ["version": Plugin.version(version)])
                plugin.hear(.sessionStart)
                #expect(plugin.opened == opened, "\(version)")
            }
        }
    }

    // MARK: - What it tells the helper

    struct Observed {
        let label: String
        let event: Event
        let lines: [String]
        var isAfterBusy = false
        var endsTheLink = false
    }

    /// Every event that is told or noted, and the lines it raises.
    static var observed: [Observed] {
        [
            Observed(label: "a main turn begins", event: .turnStart(otherText), lines: [Line.busy]),
            Observed(label: "a subagent's turn begins", event: .turnStart(otherText, "turn-a", agent: "agent-7"), lines: []),
            Observed(label: "a main turn ends with an answer", event: .turnComplete(), lines: []),
            Observed(label: "a main turn ends another way", event: .turnComplete("", reason: "error"), lines: []),
            Observed(label: "a subagent's turn ends", event: .turnComplete("Found it.", "turn-a", agent: "agent-7"), lines: []),
            Observed(label: "the session gets busy", event: .state("busy"), lines: [Line.state]),
            Observed(label: "the session waits", event: .state("waiting"), lines: [Line.state]),
            Observed(label: "from busy to waiting", event: .state("waiting"), lines: [], isAfterBusy: true),
            Observed(label: "a typed prompt", event: .prompt(), lines: [Line.local]),
            Observed(label: "another plugin's prompt", event: .prompt(origin: Event.otherPlugin), lines: [Line.local]),
            Observed(label: "a prompt of unreadable origin", event: Event.prompt().failing(at: "origin"), lines: [Line.local]),
            Observed(label: "a prompt with no origin", event: Event.prompt().without("origin"), lines: [Line.local]),
            Observed(label: "a command", event: .command(), lines: [Line.command]),
            Observed(label: "another plugin's command", event: .command(origin: Event.otherPlugin), lines: [Line.command]),
            Observed(label: "a load", event: .load, lines: [Line.load], endsTheLink: true),
            Observed(label: "a delivery", event: .receive, lines: [Line.receive]),
            Observed(label: "a stop", event: .stop, lines: [Line.stop]),
            Observed(label: "the end", event: .end, lines: [Line.end], endsTheLink: true),
        ]
    }

    @Test func everyEventBurnsFirstAndTellsItsKindAlone() throws {
        for row in Self.observed {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                if row.isAfterBusy { plugin.hear(.state("busy")) }
                let hearing = plugin.hear(row.event)
                let close: [String] = row.endsTheLink ? ["close child-1"] : []
                #expect(hearing.story == row.lines + close + Self.passed, "\(row.label): \(hearing.story)")
                #expect(hearing.isPassedOn && !hearing.isFailed, "\(row.label): it waits for no helper call")
            }
            guard !row.isAfterBusy else { continue }
            // The reply's text is there already when the event is heard: the
            // burn is what stops it.
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                #expect(plugin.prepare(Self.first) == [Line.ready(Self.first)], "\(row.label)")
                let hearing = plugin.giveLine(Line.commit(Self.first), steps: 0, then: row.event)
                #expect(plugin.held("prompt.submit") == 0, "\(row.label): submitted all the same")
                let reason: ReplyFrames.DropReason = row.event.name == "session.state" ? .notIdle : .notClean
                let answers: [String] = hearing.acts.filter { $0.name == "process.send" }.map(\.description)
                #expect(answers == row.lines + (row.endsTheLink ? [] : [Line.dropped(Self.first, reason)]), "\(row.label): \(answers)")
                if !row.endsTheLink { #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "\(row.label)") }
            }
        }
    }

    @Test func aHostWhoseEveryCallFailsChangesNoAnswer() throws {
        let more: [Event] = [.prompt(origin: Event.own), .state("idle")]
        for mode in ["throw", "reject"] {
            for event in Self.everyEvent + Self.observed.map(\.event) + more {
                // Before the link opens, with it open, and with a call that
                // was due to settle long ago.
                try Self.plugin { plugin in
                    plugin.breakEverything(mode)
                    let hearing = plugin.hear(event)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(mode): \(event.name), no link")
                }
                try Self.plugin { plugin in
                    plugin.begin()
                    plugin.report()
                    plugin.breakEverything(mode)
                    let hearing = plugin.hear(event)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(mode): \(event.name), a link")
                }
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    plugin.clock += Self.tooLate
                    plugin.breakEverything(mode)
                    let hearing = plugin.hear(event)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(mode): \(event.name), an open call")
                }
            }
        }
    }

    @Test func theIdleReportIsTheLastLineOfItsHearing() throws {
        try Self.plugin { plugin in
            plugin.begin()
            #expect(plugin.report().story == [Line.turnEnd()] + Self.passed)
            // Any other change to idle writes nothing.
            #expect(plugin.hear(.state("busy")).story == [Line.state] + Self.passed)
            #expect(plugin.hear(.state("idle")).story == Self.passed)
            #expect(plugin.hear(.state("waiting")).story == [Line.state] + Self.passed)
            #expect(plugin.hear(.state("idle")).story == Self.passed)
        }
        // Also in a hearing that writes another line.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.state("busy"))
            plugin.hear(.turnComplete())
            plugin.clock += Self.tooLate
            #expect(plugin.hear(.state("idle")).story == Self.tripped(.kept) + [Line.turnEnd()] + Self.passed)
        }
    }

    @Test func theIdleReportFollowsAnAnsweredMainTurnAlone() throws {
        let kept = "The answer before."
        let next = "The next answer."
        func world(_ label: String, isReported: Bool, _ events: [Event]) throws {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report(kept)
                plugin.hear(.state("busy"))
                for event in events { plugin.hear(event) }
                let hearing = plugin.hear(.state("idle"))
                #expect(hearing.story == (isReported ? [Line.turnEnd()] : []) + Self.passed, "\(label): \(hearing.story)")
                if plugin.lines().contains(Line.load) || plugin.lines().contains(Line.end) {
                    // The link is over: another one tells what is held.
                    plugin.hear(.turnComplete("", reason: "aborted"))
                    #expect(plugin.opened == 2, "\(label)")
                }
                #expect(plugin.story(of: Line.tailRequest) == [Line.tail(isReported ? next : kept)], "\(label)")
                #expect(plugin.prepare(Self.first) == [isReported ? Line.ready(Self.first) : Line.notReady(Self.first)], "\(label)")
            }
        }
        let start: Event = .turnStart(Self.otherText, "turn-9")
        let answered: Event = .turnComplete(next, "turn-9")
        try world("answered", isReported: true, [start, answered])
        try world("states between", isReported: true, [start, answered, .state("waiting"), .state("busy")])
        for reason in ["aborted", "refusal", "error"] {
            try world(reason, isReported: false, [start, .turnComplete(next, "turn-9", reason: reason)])
            try world("answered, then \(reason)", isReported: false, [start, answered, .turnComplete("", "turn-10", reason: reason)])
        }
        for row in Self.observed where row.event.name != "session.state" && row.label != "a main turn ends with an answer" {
            try world("between: \(row.label)", isReported: false, [start, answered, row.event])
        }
        try world("between: the plugin's own prompt", isReported: false, [start, answered, .prompt(origin: Event.own)])
        try world("a subagent's answer", isReported: false, [.turnComplete(next, "turn-a", agent: "agent-7")])
        // A second change to idle, and a change with nothing before it.
        try Self.plugin { plugin in
            plugin.begin()
            #expect(plugin.hear(.state("idle")).story == Self.passed)
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)])
            #expect(plugin.report(kept).story == [Line.turnEnd()] + Self.passed)
            plugin.hear(.state("busy"))
            #expect(plugin.hear(.state("idle")).story == Self.passed)
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)])
        }
    }

    @Test func noIdleReportIsMadeWithoutALink() throws {
        // The link is still opening when the session gets idle.
        for call in ["fs.exists", "session.id", "process.open"] {
            try Self.plugin { plugin in
                plugin.value("fs.exists", false)
                plugin.begin()
                plugin.value("fs.exists", true)
                plugin.mode(call, "hold")
                plugin.hear(.state("busy"))
                plugin.hear(.turnComplete("Too early."))
                #expect(plugin.held(call) == 1, "\(call)")
                #expect(plugin.hear(.state("idle")).story == Self.passed, "\(call)")
                #expect(plugin.lines().isEmpty, "\(call)")
                plugin.settle(call)
                #expect(plugin.lines() == [Line.hello()], "\(call): the link says hello and nothing else")
                #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "\(call)")
                #expect(plugin.story(of: Line.tailRequest) == [Line.tail("")], "\(call)")
                #expect(plugin.hear(.state("busy")).story == [Line.state] + Self.passed, "\(call)")
                #expect(plugin.hear(.state("idle")).story == Self.passed, "\(call)")
                #expect(plugin.report("Later.").story == [Line.turnEnd()] + Self.passed, "\(call)")
                #expect(plugin.story(of: Line.tailRequest) == [Line.tail("Later.")], "\(call)")
            }
        }
    }

    @Test func aPromptGoesOnAsItCame() throws {
        for isDelivering in [false, true] {
            try Self.plugin { plugin in
                if isDelivering { plugin.beginAndDeliver() } else { plugin.begin() }
                let prompts: [Event] = [
                    .prompt(), .prompt(origin: Event.otherPlugin), .prompt("/help"), .prompt(Self.reply), Event.prompt().without("origin"),
                    Event.prompt().failing(at: "origin"), .hearing(Self.otherText), .hearing(Self.otherText, isAgents: true),
                ]
                for prompt in prompts {
                    let hearing = plugin.hear(prompt)
                    #expect(hearing.isPassedOn && !hearing.isFailed, "\(prompt.name): \(hearing.answer)")
                }
            }
        }
        // A hook that failed passes it on too.
        for name in ["prompt.submit", "session.receive", "session.load"] {
            for failure in Plugin.Failure.allCases {
                try Self.plugin { plugin in
                    plugin.begin()
                    let event: Event = try #require(Self.everyEvent.first { $0.name == name })
                    #expect(plugin.hear(event, failing: failure).isPassedOn, "\(name): \(failure)")
                }
            }
        }
    }

    // MARK: - Taking a reply

    @Test func aSlotIsReadyWhileTheSessionIsAsReported() throws {
        let line: String = Line.prepare(Self.first)
        let inside: String.Index = line.index(line.startIndex, offsetBy: 30)
        try #require(line[..<inside].contains("\"slot\":\"11"))
        let shapes: [(String, [String], [String])] = [
            ("one piece", [line + "\n"], []),
            ("cut inside the slot", [String(line[..<inside]), String(line[inside...]) + "\n"], []),
            ("its line feed alone", [line, "\n"], []),
            ("a request before it", [Line.tailRequest + "\n" + line + "\n"], [Line.tail("Done.")]),
        ]
        for (label, pieces, before) in shapes {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                for piece in pieces.dropLast() {
                    #expect(Plugin.story(plugin.give(piece)).isEmpty, "\(label): nothing is done with half a line")
                    plugin.clock += 1_500
                }
                #expect(Plugin.story(plugin.give(pieces[pieces.count - 1])) == before + [Line.ready(Self.first)], "\(label)")
                // The time counts from the whole line.
                plugin.clock += Plugin.readyWindow
                #expect(plugin.commit(Self.first).map { $0.hasPrefix("prompt.submit") } == [true], "\(label)")
            }
        }
    }

    @Test func aSlotIsNotReadyOtherwise() throws {
        try Self.plugin { plugin in
            plugin.begin()
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "nothing was reported")
            plugin.report()
            plugin.hear(.prompt())
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "not clean")
            plugin.report()
            plugin.hear(.state("busy"))
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "not idle")
            plugin.report()
            #expect(plugin.prepare(Self.first) == [Line.ready(Self.first)], "the slot itself was new all along")
        }
        // A slot is used up by its submission, whatever came of it.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.dropped()
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "after a drop")
            #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.startAsExpected()
            plugin.entered(Self.reply)
            plugin.finishTurn("turn-1")
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "after its answered turn")
            #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
        }
    }

    @Test func aReplyThatDoesNotFitIsDroppedWithItsReason() throws {
        typealias Row = (label: String, reason: ReplyFrames.DropReason, slot: ReplyFrames.Slot, before: (Plugin) -> Void)
        let rows: [Row] = [
            ("another slot", .slot, Self.second, { _ in }),
            ("not clean", .notClean, Self.first, { $0.hear(.prompt()) }),
            ("not idle", .notIdle, Self.first, { $0.hear(.state("busy")) }),
            ("too late", .stale, Self.first, { $0.clock += Plugin.readyWindow + 1 }),
            ("before its time", .stale, Self.first, { $0.clock -= 1 }),
            ("cancelled", .slot, Self.first, { _ = $0.story(of: Line.cancel(Self.first)) }),
        ]
        for row in rows {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                #expect(plugin.prepare(Self.first) == [Line.ready(Self.first)], "\(row.label)")
                row.before(plugin)
                #expect(plugin.commit(row.slot) == [Line.dropped(row.slot, row.reason)], "\(row.label)")
                #expect(plugin.held("prompt.submit") == 0, "\(row.label)")
            }
        }
        // The same reply twice, the second one still inside the two seconds.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.dropped()
            plugin.clock += 10
            #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .repeated)])
            #expect(plugin.held("prompt.submit") == 1)
            #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
            #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .repeated)], "whatever slot is prepared")
        }
        // A cancel writes nothing and leaves the session as reported.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            #expect(plugin.story(of: Line.cancel(Self.second)).isEmpty)
            #expect(plugin.story(of: Line.cancel(Self.first)).isEmpty)
            #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
            #expect(plugin.commit(Self.second).count == 1 && plugin.held("prompt.submit") == 1)
        }
        // On the last millisecond it is still taken.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            plugin.clock += Plugin.readyWindow
            plugin.commit(Self.first)
            #expect(plugin.held("prompt.submit") == 1)
        }
    }

    private struct Submitted: Decodable {
        let text: String
        let asUser: Bool
    }

    @Test func aReplyIsSubmittedOnceAndAtOnce() throws {
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            // The watch is on from the call itself: a hearing in the middle
            // of it counts.
            plugin.hearDuringSubmit(.hearing(Self.reply))
            let acts: [Plugin.Act] = plugin.giveLine(Line.commit(Self.first))
            #expect(Plugin.story(acts).count == 3 && plugin.held("prompt.submit") == 1, "\(Plugin.story(acts))")
            let call: Plugin.Act = try #require(acts.first { $0.name == "prompt.submit" })
            #expect(call.token == "asUser,text" && call.count == 1, "two members, \(call.token)")
            let submitted: Submitted = try JSONDecoder().decode(Submitted.self, from: Data(call.detail.utf8))
            #expect(submitted.text == Self.reply && submitted.asUser)
            #expect(plugin.hear(.turnStart(Self.reply)).story == [Line.busy] + Self.passed)
            #expect(plugin.entered(Self.reply).map(\.description) == [Line.started(Self.first), Self.deliveredShown])
        }
        // An event at any step of the way is either seen, or too late: never
        // between the last check and the call.
        var seen = 0
        var after = 0
        for steps in 0..<12 {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.prepare(Self.first)
                let names: [String] = plugin.giveLine(Line.commit(Self.first), steps: steps, then: .prompt()).acts.map(\.name)
                let heard: Int = try #require(names.firstIndex(of: "next"))
                if let call = names.firstIndex(of: "prompt.submit") {
                    #expect(call < heard, "\(steps) steps: submitted after the prompt was heard")
                    after += 1
                } else {
                    seen += 1
                }
            }
        }
        #expect(seen > 0 && after > 0, "vacuity: \(seen) seen, \(after) after")
    }

    // MARK: - Commands

    @Test func aCommandInAReplyIsAnsweredInPlace() throws {
        for isDelivering in [false, true] {
            try Self.plugin { plugin in
                if isDelivering { plugin.beginAndDeliver() } else { plugin.begin(); plugin.report(); plugin.prepare(Self.first) }
                let hearing = plugin.hear(.command("clear", origin: Event.own))
                #expect(hearing.story == [Line.trip(.command), "return"], "\(hearing.story)")
                #expect(hearing.isAnswered && hearing.nextCount == 0 && hearing.answer == Plugin.inPlaceAnswer, "\(hearing.answer)")
                #expect(plugin.shown().isEmpty, "its own text is the line")
                #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
                #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .tripped)])
                // A second one is answered the same and reported no more.
                let again = plugin.hear(.command("clear", origin: Event.own))
                #expect(again.story == ["return"] && again.answer == Plugin.inPlaceAnswer)
            }
        }
    }

    @Test func anyOtherCommandGoesOn() throws {
        let origins: [[String: Any]] = [Event.composer, Event.otherPlugin, ["kind": "plugin"], ["name": Event.ownName], [:],
                                        ["kind": "plugin", "name": Event.ownName.uppercased()],
                                        ["kind": "plugin", "name": Event.ownName + "-2"]]
        for origin in origins {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                let hearing = plugin.hear(.command(origin: origin))
                #expect(hearing.isPassedOn && hearing.story == [Line.command] + Self.passed, "\(origin): \(hearing.story)")
                #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)])
            }
            for failure in Plugin.Failure.allCases {
                try Self.plugin { plugin in
                    plugin.begin()
                    plugin.report()
                    let hearing = plugin.hear(.command(origin: origin), failing: failure)
                    #expect(hearing.isPassedOn, "\(origin), \(failure)")
                    #expect(hearing.story.filter { $0 == Line.command }.count == 1, "\(origin), \(failure): \(hearing.story)")
                    #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)])
                }
            }
        }
    }

    @Test func aCommandInAReplyIsAnsweredInPlaceAlsoWhenTheHookFailed() throws {
        for failure in [Plugin.Failure.atOnce, .limit] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                let hearing = plugin.hear(.command("clear", origin: Event.own), failing: failure)
                #expect(hearing.story == [Line.trip(.command), "return"], "\(failure): \(hearing.story)")
                #expect(hearing.isAnswered && hearing.nextCount == 0 && hearing.answer == Plugin.inPlaceAnswer, "\(failure)")
                #expect(!hearing.isSkipped && plugin.shown().isEmpty)
            }
        }
    }

    // MARK: - The end of the answer

    static func units(_ text: String) -> [UInt16] { Array(text.utf16) }

    @Test func theTailIsTheEndOfTheHeldAnswer() throws {
        let bound = 5_461
        let smile: [UInt16] = Self.units("\u{1F600}")
        func ascii(_ count: Int) -> [UInt16] { [UInt16](repeating: 0x61, count: count) }
        func written(_ units: [UInt16]) -> String { Line.tail(String(decoding: units, as: UTF16.self)) }
        let rows: [(String, [UInt16], [UInt16])] = [
            ("short", Self.units("All done.\n"), Self.units("All done.\n")),
            ("empty", [], []),
            ("as long as it may be", ascii(bound), ascii(bound)),
            ("one more", [0x62] + ascii(bound), ascii(bound)),
            ("much longer", [0x62] + ascii(40_000) + [0x63], ascii(bound - 1) + [0x63]),
            ("a pair at the cut", smile + ascii(bound - 1), ascii(bound - 1)),
            ("a pair just inside", [0x62] + smile + ascii(bound - 2), smile + ascii(bound - 2)),
            ("wide letters", [UInt16](repeating: 0x20AC, count: bound + 7), [UInt16](repeating: 0x20AC, count: bound)),
            ("a NUL", [0x61, 0, 0x62], []),
            ("half a pair, the first", [0x61, smile[0], 0x62], []),
            ("half a pair, the first, at the end", [0x61, smile[0]], []),
            ("half a pair, the second", [0x61, smile[1], 0x62], []),
            ("a pair the wrong way round", [smile[1], smile[0]], []),
            ("a NUL before the part that is kept", [0] + ascii(bound), []),
            ("half a pair before the part that is kept", [smile[0]] + ascii(bound), []),
        ]
        for (label, answer, tail) in rows {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report(plugin.text(units: answer))
                #expect(plugin.story(of: Line.tailRequest) == [written(tail)], "\(label)")
            }
        }
        try Self.plugin { plugin in
            plugin.begin()
            #expect(plugin.story(of: Line.tailRequest) == [Line.tail("")], "nothing is held")
        }
        // An empty answer takes the place of the one before it.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report("The answer.")
            plugin.report("")
            #expect(plugin.story(of: Line.tailRequest) == [Line.tail("")])
        }
    }

    @Test func noTailIsSentUnasked() throws {
        try Self.plugin { plugin in
            plugin.begin()
            for event in Self.observed.map(\.event) where !["session.load", "session.end"].contains(event.name) { plugin.hear(event) }
            plugin.report("The answer.")
            plugin.prepare(Self.first)
            plugin.commit(Self.first)
            plugin.startAsExpected()
            plugin.entered(Self.reply)
            #expect(!plugin.lines().contains { $0.hasPrefix("{\"frame\":\"tail\"") })
            // A subagent's answer is never held.
            plugin.hear(.turnComplete("A subagent's words.", "turn-a", agent: "agent-7"))
            plugin.hear(.state("idle"))
            #expect(plugin.story(of: Line.tailRequest) == [Line.tail("The answer.")])
        }
    }

    // MARK: - The end of the link

    @Test func whateverIsNotAFrameEndsTheLink() throws {
        typealias End = (label: String, act: (Plugin) -> [Plugin.Act])
        var ends: [End] = [
            ("the helper ends", { $0.giveExit() }),
            ("an error piece", { $0.give(piece: ["stream": "stderr", "text": "word\n"]) }),
            ("an error piece that holds a frame", { $0.give(piece: ["stream": "stderr", "text": Line.tailRequest + "\n"]) }),
            ("a read that rejects", { $0.rejectRead() }),
            ("a piece with no text", { $0.give(piece: ["stream": "stdout"]) }),
            ("a goodbye", { $0.giveLine(Line.bye) }),
        ]
        let lines: [String] = ["", "word", "{\"frame\":\"tail?\"", "{\"frame\":\"other\"}", "null", "7", "[]", "\"tail?\"", "{}",
                               "{\"frame\":\"prepare\"}", "{\"frame\":\"prepare\",\"slot\":5}", "{\"frame\":\"commit\",\"slot\":\"11\"}",
                               "{\"frame\":\"commit\",\"slot\":\"11\",\"text\":7}", "{\"frame\":\"other\",\"slot\":\"11\"}"]
        for line in lines { ends.append(("the line \(line)", { $0.giveLine(line) })) }
        for end in ends {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.prepare(Self.first)
                #expect(Plugin.story(end.act(plugin)) == ["close child-1"], "\(end.label)")
                #expect(Plugin.story(plugin.giveLine(Line.commit(Self.first))).isEmpty, "\(end.label): the old link is over")
                #expect(plugin.hear(.state("busy")).story == Self.passed, "\(end.label): nothing is said on it")
                // The next link knows nothing of the slot.
                #expect(plugin.opened == 1, "\(end.label): not opened by itself")
                plugin.report()
                #expect(plugin.opened == 2, "\(end.label)")
                plugin.report()
                #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .slot)], "\(end.label)")
                #expect(plugin.held("prompt.submit") == 0, "\(end.label)")
            }
        }
        // Two lines in one piece: what follows the end is not taken.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            let acts: [Plugin.Act] = plugin.give(Line.bye + "\n" + Line.commit(Self.first) + "\n")
            #expect(Plugin.story(acts) == ["close child-1"])
        }
    }

    @Test func textWithNoLineFeedIsDroppedWithTheLink() throws {
        let ends: [(String, (Plugin) -> [Plugin.Act])] = [("the helper ends", { $0.giveExit() }), ("a read that rejects", { $0.rejectRead() })]
        for (label, end) in ends {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.prepare(Self.first)
                #expect(Plugin.story(plugin.give(Line.commit(Self.first))).isEmpty, "\(label)")
                #expect(Plugin.story(end(plugin)) == ["close child-1"], "\(label)")
                #expect(plugin.held("prompt.submit") == 0, "\(label)")
                plugin.report("The answer.")
                #expect(plugin.opened == 2, "\(label)")
                #expect(plugin.story(of: Line.tailRequest) == [Line.tail("The answer.")], "\(label): the next link starts with no text")
            }
        }
    }

    @Test func textWithNoLineFeedIsHeldToTheLongestLine() throws {
        let bound: Int = ReplyFrames.longestEscapedLine
        /// A tail request, filled up with spaces to a length.
        func request(_ length: Int) -> String {
            let start = "{\"frame\":\"tail?\""
            return start + String(repeating: " ", count: length - start.count - 1) + "}"
        }
        // As long as the longest line: it waits for its line feed.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report("The answer.")
            #expect(Plugin.story(plugin.give(request(bound))).isEmpty)
            #expect(Plugin.story(plugin.give("\n")) == [Line.tail("The answer.")])
        }
        // One longer ends the link, in one piece, in two and after a line.
        let pieces: [(String, [String])] = [
            ("one piece", [request(bound + 1)]), ("two pieces", [request(bound), " "]),
            ("after a line", [Line.cancel(Self.first) + "\n" + request(bound + 1)]),
        ]
        for (label, given) in pieces {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.prepare(Self.first)
                for piece in given.dropLast() { #expect(Plugin.story(plugin.give(piece)).isEmpty, "\(label)") }
                #expect(Plugin.story(plugin.give(given[given.count - 1])) == ["close child-1"], "\(label)")
                #expect(Plugin.story(plugin.give("\n" + Line.commit(Self.first) + "\n")).isEmpty, "\(label): the old link is over")
                #expect(plugin.held("prompt.submit") == 0, "\(label)")
            }
        }
    }

    @Test func aLoadOrTheEndClosesTheLinkAndOneThatOpens() throws {
        for (event, line) in [(Event.load, Line.load), (Event.end, Line.end)] {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.prepare(Self.first)
                #expect(plugin.hear(event).story == [line, "close child-1"] + Self.passed)
                #expect(Plugin.story(plugin.giveLine(Line.commit(Self.first))).isEmpty)
                let before: Int = plugin.count
                plugin.value("session.id", "another-1")
                plugin.report()
                plugin.report()
                #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .slot)], "its slot went with it")
                #expect(plugin.prepare(Self.second) == [Line.ready(Self.second, "another-1")])
                let lines: [String] = plugin.lines(since: before)
                #expect(lines.contains(Line.hello("another-1")) && lines.contains(Line.turnEnd("another-1")))
                #expect(!lines.contains { $0.contains(Plugin.session) }, "the session ID read before is gone")
            }
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                plugin.hear(event)
                plugin.report()
                plugin.report()
                #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
                let late: [Plugin.Act] = plugin.giveLine(Line.commit(Self.second), to: "child-1")
                #expect(Plugin.story(late).isEmpty, "\(event.name): a line of the link before is not taken")
                plugin.commit(Self.second)
                #expect(plugin.calls("prompt.submit") == 1, "\(event.name): the slot is still there for its own link")
            }
            for call in ["env.get", "fs.exists", "session.surfaces", "session.info", "session.version", "session.id", "process.open"] {
                try Self.plugin { plugin in
                    plugin.mode(call, "hold")
                    plugin.begin()
                    #expect(plugin.held(call) == 1, "\(call)")
                    #expect(plugin.hear(event).story == Self.passed, "\(event.name), \(call): no line without a link")
                    let values: [String: Any] = ["env.get": Plugin.home, "fs.exists": true, "session.surfaces": ["terminal"],
                                                 "session.info": ["isHosted": false], "session.id": Plugin.session,
                                                 "session.version": ["version": Plugin.lowestVersion]]
                    let acts: [Plugin.Act] = plugin.settle(call, with: values[call])
                    #expect(plugin.lines().isEmpty, "\(event.name), \(call): nothing is written on it")
                    if call == "process.open" { #expect(Plugin.story(acts) == ["close child-1"]) }
                    #expect(plugin.opened == (call == "process.open" ? 1 : 0), "\(event.name), \(call)")
                    plugin.mode(call, "value")
                    plugin.value("session.id", "another-1")
                    plugin.hear(.turnComplete())
                    #expect(plugin.lines() == [Line.hello("another-1")], "\(event.name), \(call)")
                }
            }
        }
    }

    // MARK: - The lines

    @Test func everyLineIsTheWritersOwn() throws {
        let vectors: ReplyFramesVectors = try #require(ReplyFramesVectors())
        let slot: ReplyFrames.Slot = vectors.slot
        let tail: String = String(decoding: ReplyFramesVectors.tailTextBytes, as: UTF8.self)
        var written: Set<String> = []
        func world(_ body: (Plugin) throws -> Void) throws {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report(tail)
                try body(plugin)
                written.formUnion(plugin.lines())
            }
        }
        try world { plugin in
            plugin.story(of: Line.tailRequest)
            plugin.prepare(slot)
            plugin.story(of: Line.commit(slot))
            plugin.startAsExpected()
            plugin.entered(Self.reply)
            for event in [Event.prompt(), .command(), .receive, .stop, .load] { plugin.hear(event) }
        }
        try world { plugin in
            plugin.hear(.state("busy"))
            plugin.prepare(slot)
            plugin.hear(.end)
        }
        // Each reason and each code, for the table's slot.
        try world { $0.commit(slot) }
        try world { $0.prepare(slot); $0.hear(.prompt()); $0.commit(slot) }
        try world { $0.prepare(slot); $0.hear(.state("busy")); $0.commit(slot) }
        try world { $0.prepare(slot); $0.clock += 5_000; $0.commit(slot) }
        try world { $0.prepare(slot); $0.commit(slot); $0.commit(slot); $0.dropped(); $0.commit(slot) }
        try world { $0.prepare(slot); $0.commit(slot); $0.fail("prompt.submit") }
        try world { $0.hear(.command(origin: Event.own)); $0.commit(slot) }
        try world { $0.prepare(slot); $0.commit(slot); $0.hear(.turnStart(Self.otherText)) }
        try world { $0.prepare(slot); $0.commit(slot); $0.clock += Self.tooLate; $0.hear(.turnStart(Self.reply)) }
        try world { $0.prepare(slot); $0.commit(slot); $0.entered(Self.otherText) }
        var compared = 0
        for row in vectors.rows where row.frame.kind.side == .session && row.forms.contains(.escaped) {
            compared += 1
            if case .hello = row.frame { continue }
            #expect(written.contains(row.line), "never written: \(row.line)")
        }
        #expect(compared == 27, "vacuity: \(compared) lines")
        // `hello` for the table's session ID and the version the test states.
        #expect(written.contains(Line.hello(String(decoding: ReplyFramesVectors.sessionBytes, as: UTF8.self))))
    }

    @Test func theTailIsWrittenAsTheWireWritesIt() throws {
        let texts: [String] = ["\"", "\\", "\u{8}", "\u{C}", "\n", "\r", "\t", "\u{1B}", "\u{7F}", "\u{E9}", "\u{20AC}", "\u{2028}", "\u{1F600}",
                               "a/b", "\u{80}", "\u{FEFF}", "\u{FFFF}", "\u{10FFFF}", Self.reply]
        for text in texts {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report(text)
                #expect(plugin.story(of: Line.tailRequest) == [Line.tail(text)], "\(text.unicodeScalars.map(\.value))")
            }
        }
    }

    // MARK: - One reply at a time

    @Test func aSecondReplyIsDroppedWhileOneIsOpenAndAfterATrip() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .unsettled)])
            #expect(plugin.commit(Self.second) == [Line.dropped(Self.second, .unsettled)])
            #expect(plugin.held("prompt.submit") == 1)
        }
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            plugin.hear(.command(origin: Event.own))
            #expect(plugin.commit(Self.first) == [Line.dropped(Self.first, .tripped)])
            #expect(plugin.held("prompt.submit") == 0)
        }
        // The same with everything else in order again.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart(Self.otherText))
            plugin.dropped()
            plugin.report()
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
            #expect(plugin.commit(Self.second) == [Line.dropped(Self.second, .tripped)])
            #expect(plugin.held("prompt.submit") == 1)
        }
    }

    // MARK: - The reply's own start

    @Test func theRepliesOwnStartIsReported() throws {
        let hearing: Event = .hearing(Self.reply)
        let orders: [(String, [Event])] = [("nothing between", [hearing]), ("busy first", [.state("busy"), hearing]),
                                           ("busy after", [hearing, .state("busy")])]
        for (label, events) in orders {
            for moment in [0, Self.onTime] {
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    plugin.clock += moment
                    for event in events { #expect(plugin.hear(event).isPassedOn, "\(label)") }
                    let before: Int = plugin.count
                    let start = plugin.hear(.turnStart(Self.reply))
                    #expect(start.isPassedOn && start.story == [Line.busy] + Self.passed, "\(label): \(start.story)")
                    #expect(Plugin.story(plugin.entered(Self.reply)) == [Line.started(Self.first), Self.deliveredShown], "\(label)")
                    #expect(plugin.cancels().isEmpty && plugin.shown() == [Fixed.delivered], "\(label)")
                    #expect(plugin.lines(since: before) == [Line.busy, Line.started(Self.first)], "\(label)")
                    // The watch is over, and the next reply is taken.
                    plugin.finishTurn("turn-1")
                    #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)], "\(label)")
                }
            }
        }
    }

    @Test func aStartThatSettlesTooLateIsNotReportedAsStarted() throws {
        for event in [Event.stop, .prompt(), .hearing(Self.otherText)] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.startAsExpected()
                plugin.clock += Self.tooLate
                let hearing = plugin.hear(event)
                #expect(hearing.acts.filter { $0.name == "process.send" }.first?.description == Line.trip(.mismatch), "\(event.name)")
                #expect(plugin.entered(Self.reply).isEmpty, "\(event.name)")
                #expect(plugin.shown() == [Fixed.trip], "\(event.name)")
                #expect(plugin.trips == [Line.trip(.mismatch)], "\(event.name)")
            }
        }
        // And a line of the helper's.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.startAsExpected()
            plugin.clock += Self.tooLate
            #expect(plugin.story(of: Line.tailRequest) == Self.tripped(.mismatch) + [Line.tail("Done.")])
            #expect(plugin.entered(Self.reply).isEmpty)
        }
    }

    @Test func aStartIsPassedAlsoWhenTheHelperEnded() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.hearing(Self.reply))
            #expect(Plugin.story(plugin.giveExit()) == ["close child-1"])
            try Self.expectPassedWithoutALink(plugin)
        }
    }

    @Test func aStartIsPassedAlsoAfterAGoodbye() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.story(of: Line.bye) == ["close child-1"])
            plugin.hear(.hearing(Self.reply))
            try Self.expectPassedWithoutALink(plugin)
        }
    }

    static func expectPassedWithoutALink(_ plugin: Plugin) throws {
        let start = plugin.hear(.turnStart(reply))
        #expect(start.isPassedOn && start.story == passed, "\(start.story)")
        #expect(plugin.entered(reply).map(\.description) == [deliveredShown], "no line, no throw, no helper")
        #expect(plugin.opened == 1 && plugin.cancels().isEmpty)
    }

    @Test func aStartThePromptHookNeverHeardIsNotConfirmed() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            let start = plugin.hear(.turnStart(Self.reply))
            #expect(start.isPassedOn && start.story == Self.tripped(.mismatch) + [Line.busy] + Self.passed, "\(start.story)")
            #expect(plugin.entered(Self.reply).isEmpty)
            #expect(plugin.shown() == [Fixed.trip] && plugin.cancels().isEmpty)
        }
    }

    @Test func aHearingCountsForOneReplyOnly() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.startAsExpected()
            plugin.entered(Self.reply)
            plugin.finishTurn("turn-1")
            plugin.prepare(Self.second)
            plugin.commit(Self.second)
            #expect(plugin.held("prompt.submit") == 2)
            let start = plugin.hear(.turnStart(Self.reply, "turn-2"))
            #expect(start.story == Self.tripped(.mismatch) + [Line.busy] + Self.passed, "\(start.story)")
            #expect(plugin.entered(Self.reply).isEmpty)
            #expect(plugin.lines().filter { $0 == Line.started(Self.first) || $0 == Line.started(Self.second) } == [Line.started(Self.first)])
            #expect(plugin.shown() == [Fixed.delivered, Fixed.trip])
        }
    }

    /// Never reported as started, and never shown as such.
    static func expectNeverStarted(_ plugin: Plugin, _ label: String) {
        #expect(!plugin.lines().contains(Line.started(first)), "\(label): reported as started")
        #expect(!plugin.shown().contains(Fixed.delivered), "\(label): shown as started")
    }

    /// Runs the reply's own order with events before the prompt hook hears
    /// it, or between that and the start.
    static func expectNeverStarted(_ label: String, between events: [Event]) throws {
        for isBeforeHearing in [true, false] {
            try plugin { plugin in
                plugin.beginAndDeliver()
                if !isBeforeHearing { plugin.hear(.hearing(reply)) }
                for event in events { plugin.hear(event) }
                if isBeforeHearing { plugin.hear(.hearing(reply)) }
                plugin.hear(.turnStart(reply))
                plugin.entered(reply)
                expectNeverStarted(plugin, label)
                #expect(plugin.shown() == [Fixed.trip], "\(label)")
            }
        }
    }

    @Test func oneThingOtherwiseAndTheStartIsNotReported() throws {
        try Self.expectNeverStarted("a prompt", between: [.prompt()])
        try Self.expectNeverStarted("a command", between: [.command()])
        try Self.expectNeverStarted("a load", between: [.load])
        try Self.expectNeverStarted("a delivery", between: [.receive])
        try Self.expectNeverStarted("a stop", between: [.stop])
        try Self.expectNeverStarted("another plugin's prompt", between: [.prompt(origin: Event.otherPlugin)])
        try Self.expectNeverStarted("a prompt of unreadable origin", between: [Event.prompt().failing(at: "origin")])
        try Self.expectNeverStarted("another start of the session", between: [.sessionStart])
        typealias Row = (label: String, run: (Plugin) -> Void)
        let rows: [Row] = [
            ("the text differs", { $0.startAsExpected(); $0.entered("other words") }),
            ("the text ends with a space", { $0.startAsExpected(); $0.entered(Self.reply + " ") }),
            ("no text", { $0.startAsExpected(); $0.settle("prompt.submit", with: [String: Any]()) }),
            ("too late", { $0.hear(.hearing(Self.reply)); $0.clock += Self.tooLate; $0.hear(.turnStart(Self.reply)); $0.entered(Self.reply) }),
            ("before its time", { $0.hear(.hearing(Self.reply)); $0.clock -= 1; $0.hear(.turnStart(Self.reply)); $0.entered(Self.reply) }),
            ("a second start", { $0.startAsExpected(); $0.hear(.turnStart(Self.reply, "turn-2")); $0.entered(Self.reply) }),
            ("another turn before it settled", { $0.startAsExpected(); $0.hear(.turnStart(Self.otherText, "turn-2")); $0.entered(Self.reply) }),
            ("it never settles", { $0.startAsExpected() }),
        ]
        for row in rows {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                row.run(plugin)
                Self.expectNeverStarted(plugin, row.label)
            }
        }
    }

    @Test func aTurnOrAStateBetweenAndTheStartIsNotReported() throws {
        try Self.expectNeverStarted("a main turn's end", between: [.turnComplete()])
        try Self.expectNeverStarted("a subagent's end", between: [.turnComplete("Found it.", "turn-a", agent: "agent-7")])
        try Self.expectNeverStarted("a subagent's start", between: [.turnStart(Self.otherText, "turn-a", agent: "agent-7")])
        try Self.expectNeverStarted("a subagent's start with the same text", between: [.turnStart(Self.reply, "turn-a", agent: "agent-7")])
        try Self.expectNeverStarted("idle", between: [.state("idle")])
        try Self.expectNeverStarted("waiting", between: [.state("waiting")])
        try Self.expectNeverStarted("busy twice", between: [.state("busy"), .state("busy")])
    }

    @Test func aHearingOutOfOrderIsRefusedAndNotReported() throws {
        typealias Row = (label: String, run: (Plugin) -> Void)
        let rows: [Row] = [
            ("too late", { $0.clock += Self.tooLate }),
            ("something else first", { $0.hear(.turnComplete()) }),
            ("a second hearing", { $0.hear(.hearing(Self.reply)) }),
        ]
        for row in rows {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                row.run(plugin)
                #expect(plugin.hear(.hearing(Self.reply)).isBlocked, "\(row.label)")
                plugin.hear(.turnStart(Self.reply))
                plugin.entered(Self.reply)
                Self.expectNeverStarted(plugin, row.label)
            }
        }
    }

    // MARK: - Held back

    @Test func anotherTurnFirstMeansTheReplyWasHeldBack() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            let start = plugin.hear(.turnStart(Self.otherText, "turn-1"))
            #expect(start.isPassedOn && start.story == Self.tripped(.kept) + [Line.busy] + Self.passed, "\(start.story)")
            let next = plugin.hear(.turnStart("more words", "turn-2"))
            #expect(next.isPassedOn && next.story == [Line.busy] + Self.passed, "\(next.story)")
            #expect(plugin.cancels().isEmpty)
        }
    }

    typealias Moment = (label: String, act: (Plugin) -> [String])

    /// Every event, every line and the link's end, each as one thing heard.
    static var everythingHeard: [Moment] {
        var moments: [Moment] = observed.map { row in ("\(row.label)", { $0.hear(row.event).story }) }
        moments.append(("another start of the session", { $0.hear(.sessionStart).story }))
        moments.append(("idle", { $0.hear(.state("idle")).story }))
        moments.append(("the prompt hook, another text", { $0.hear(.hearing(otherText)).story }))
        moments.append(("the prompt hook, the reply", { $0.hear(.hearing(reply)).story }))
        for (label, line) in [("a tail request", Line.tailRequest), ("a prepare", Line.prepare(second)), ("a commit", Line.commit(second)),
                              ("a cancel", Line.cancel(first)), ("a goodbye", Line.bye), ("no frame", "word")] {
            moments.append((label, { $0.story(of: line) }))
        }
        moments.append(("the helper's end", { Plugin.story($0.giveExit()) }))
        moments.append(("a read that rejects", { Plugin.story($0.rejectRead()) }))
        return moments
    }

    @Test func theFirstThingHeardAfterTheWindowSaysHeldBack() throws {
        for moment in Self.everythingHeard {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.clock += Self.tooLate
                let story: [String] = moment.act(plugin)
                #expect(story.contains(Self.tripShown), "\(moment.label): \(story)")
                #expect(plugin.trips == (story.contains("close child-1") && !story.contains(Line.trip(.kept)) ? [] : [Line.trip(.kept)]),
                        "\(moment.label): \(plugin.trips)")
                plugin.hear(.receive)
                #expect(plugin.shown() == [Fixed.trip] && plugin.trips.count <= 1, "\(moment.label): once")
            }
        }
        // On the last millisecond nothing is said yet.
        for moment in Self.everythingHeard where !["a main turn begins", "the prompt hook, the reply"].contains(moment.label) {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.clock += Self.onTime
                _ = moment.act(plugin)
                #expect(plugin.shown().isEmpty && plugin.trips.isEmpty, "\(moment.label): too early")
            }
        }
    }

    @Test func afterAPassedStartItSaysMismatchInstead() throws {
        for moment in Self.everythingHeard {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.startAsExpected()
                plugin.clock += Self.tooLate
                let story: [String] = moment.act(plugin)
                #expect(story.contains(Self.tripShown), "\(moment.label): \(story)")
                #expect(!plugin.trips.contains(Line.trip(.kept)) && plugin.trips.count <= 1, "\(moment.label): \(plugin.trips)")
                if !story.contains("close child-1") || story.contains(Line.trip(.mismatch)) {
                    #expect(plugin.trips == [Line.trip(.mismatch)], "\(moment.label): \(plugin.trips)")
                }
                plugin.hear(.receive)
                #expect(plugin.shown() == [Fixed.trip] && plugin.trips.count <= 1, "\(moment.label): once")
            }
        }
    }

    // MARK: - The cancel

    @Test func aStartOutOfOrderIsCancelledAsItBegins() throws {
        typealias Row = (label: String, before: (Plugin) -> Void, lines: [String])
        let late: [String] = Self.tripped(.late)
        let rows: [Row] = [
            ("held back before", { $0.hear(.turnStart(Self.otherText, "turn-1")) }, []),
            ("something else before", { $0.hear(.turnComplete()) }, late),
            ("late", { $0.clock += Self.tooLate }, late),
            ("before its time", { $0.clock -= 1 }, late),
            ("a second one", { $0.startAsExpected() }, late),
            ("after a second hearing", { $0.hear(.hearing(Self.reply)); $0.hear(.hearing(Self.reply)) }, []),
        ]
        for row in rows {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                row.before(plugin)
                let start = plugin.hear(.turnStart(Self.reply, "turn-9"))
                #expect(start.story == Self.cancelledStart("turn-9", row.lines), "\(row.label): \(start.story)")
                #expect(start.isPassedOn && !start.isFailed, "\(row.label)")
                #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "\(row.label)")
                plugin.entered(Self.reply)
                Self.expectNeverStarted(plugin, row.label)
            }
        }
    }

    @Test func aCancelAfterATripTripsNoMore() throws {
        // The trip of a start the prompt hook never heard, then a second one.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart(Self.reply))
            #expect(plugin.trips == [Line.trip(.mismatch)])
            let start = plugin.hear(.turnStart(Self.reply, "turn-2"))
            #expect(start.story == ["cancel turn-2", Line.busy] + Self.passed, "\(start.story)")
        }
        // And the trip of a call that settled with no start.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.entered(Self.reply).map(\.description) == Self.tripped(.mismatch))
            plugin.clock += Self.tooLate
            let start = plugin.hear(.turnStart(Self.reply, "turn-2"))
            #expect(start.story == ["cancel turn-2", Line.busy] + Self.passed, "\(start.story)")
            #expect(plugin.trips == [Line.trip(.mismatch)])
        }
    }

    @Test func aSubagentsStartIsNeverTheReplies() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.hearing(Self.reply))
            let start = plugin.hear(.turnStart(Self.reply, "turn-a", agent: "agent-7"))
            #expect(start.isPassedOn && start.story == Self.passed, "\(start.story)")
            #expect(plugin.cancels().isEmpty)
            let own = plugin.hear(.turnStart(Self.reply))
            #expect(own.story == Self.cancelledStart("turn-1", Self.tripped(.late)), "\(own.story)")
        }
    }

    @Test func twoStartsWithTheSameTextAreBothCancelled() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.clock += Self.tooLate
            plugin.hear(.turnStart(Self.reply, "turn-1"))
            plugin.hear(.turnStart(Self.reply, "turn-2"))
            plugin.entered(Self.reply)
            #expect(plugin.cancels() == ["turn-1", "turn-2"])
            #expect(plugin.trips == [Line.trip(.late)] && plugin.shown() == [Fixed.trip])
            for turn in ["turn-1", "turn-2"] {
                #expect(plugin.hear(.cancelledTurn(turn)).story == ["log " + Fixed.cancelled] + Self.passed, "\(turn)")
            }
            #expect(plugin.hear(.turnStart(Self.reply, "turn-3")).story == [Line.busy] + Self.passed, "the watch has ended")
        }
    }

    @Test func aStartAfterThePromptWasPassedIsCancelledAllTheSame() throws {
        let rows: [(String, (Plugin) -> Void)] = [("late", { $0.clock += Self.tooLate }), ("something else", { $0.hear(.turnComplete()) })]
        for (label, before) in rows {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                #expect(plugin.hear(.hearing(Self.reply)).isPassedOn, "\(label)")
                before(plugin)
                let start = plugin.hear(.turnStart(Self.reply, "turn-9"))
                #expect(start.story == Self.cancelledStart("turn-9", Self.tripped(.late)), "\(label): \(start.story)")
                #expect(plugin.trips.count == 1, "\(label)")
            }
        }
    }

    @Test func aFailedStartHookCancelsTheSameText() throws {
        for failure in Plugin.Failure.allCases {
            for isInOrder in [true, false] {
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    plugin.hear(.hearing(Self.reply))
                    if !isInOrder { plugin.clock += Self.tooLate }
                    let start = plugin.hear(.turnStart(Self.reply, "turn-9"), failing: failure)
                    #expect(start.isPassedOn && start.isFailed, "\(failure)")
                    #expect(plugin.cancels() == ["turn-9"], "\(failure), in order: \(isInOrder)")
                    #expect(plugin.trips == [Line.trip(.late)] && plugin.shown() == [Fixed.trip], "\(failure): \(plugin.trips)")
                    let story: [String] = start.story.filter { $0 != "return" }
                    if failure != .afterwards { #expect(story.first == "cancel turn-9", "\(failure): \(story)") }
                    #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "\(failure)")
                    plugin.entered(Self.reply)
                    Self.expectNeverStarted(plugin, "\(failure)")
                }
            }
        }
    }

    @Test func aFailedStartHookPassesEverythingElseOn() throws {
        for failure in Plugin.Failure.allCases {
            try Self.plugin { plugin in
                plugin.begin()
                plugin.report()
                #expect(plugin.hear(.turnStart(Self.reply), failing: failure).isPassedOn, "\(failure): no watch")
                #expect(plugin.cancels().isEmpty && plugin.trips.isEmpty, "\(failure)")
                #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)], "\(failure): a turn began")
            }
            for event in [Event.turnStart(Self.otherText), .turnStart(Self.reply, "turn-a", agent: "agent-7")] {
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    #expect(plugin.hear(event, failing: failure).isPassedOn, "\(failure)")
                    #expect(plugin.cancels().isEmpty, "\(failure)")
                }
            }
        }
    }

    // MARK: - What became of a cancelled turn

    @Test func aTurnThatWasCancelledInTimeIsToldAsSuch() throws {
        for isSettledFirst in [true, false] {
            for isResolved in [true, false] {
                try Self.plugin { plugin in
                    plugin.deliverAndCancel("turn-9")
                    if isSettledFirst { plugin.entered(Self.reply) }
                    if isResolved { plugin.settle("turn.abort", with: plugin.nothing) }
                    let end = plugin.hear(.cancelledTurn("turn-9"))
                    #expect(end.isPassedOn && end.story == ["log " + Fixed.cancelled] + Self.passed, "\(end.story)")
                    if !isSettledFirst {
                        // The watch goes on until the call has settled.
                        #expect(plugin.hear(.turnStart(Self.reply, "turn-10")).story.first == "cancel turn-10")
                        plugin.hear(.cancelledTurn("turn-10"))
                        plugin.entered(Self.reply)
                    }
                    #expect(plugin.hear(.hearing(Self.reply)).story == Self.passed, "the watch has ended")
                    #expect(plugin.hear(.turnStart(Self.reply, "turn-11")).story == [Line.busy] + Self.passed)
                    Self.expectNeverStarted(plugin, "cancelled")
                }
            }
        }
    }

    @Test func theWatchGoesOnUntilTheCancelledTurnHasEnded() throws {
        try Self.plugin { plugin in
            plugin.deliverAndCancel("turn-9")
            plugin.entered(Self.reply)
            #expect(plugin.hear(.hearing(Self.reply)).isBlocked)
            #expect(plugin.hear(.turnStart(Self.reply, "turn-10")).story == ["cancel turn-10", Line.busy] + Self.passed)
            for turn in ["turn-9", "turn-10"] {
                #expect(plugin.hear(.cancelledTurn(turn)).story == ["log " + Fixed.cancelled] + Self.passed, "\(turn)")
            }
            #expect(plugin.hear(.hearing(Self.reply)).story == Self.passed, "the watch has ended")
            #expect(plugin.trips == [Line.trip(.late)])
            Self.expectNeverStarted(plugin, "cancelled")
        }
    }

    @Test func anyOtherEndIsToldAsHavingRun() throws {
        typealias Row = (label: String, isRejected: Bool, isResolved: Bool, end: Event)
        let end: Event = .cancelledTurn("turn-9")
        let rows: [Row] = [
            ("another reason", false, false, end.with("reason", "error")),
            ("no reason", false, false, end.without("reason")),
            ("words were counted", false, false, end.with("usage", ["output": 1])),
            ("words were counted, null", false, false, end.with("usage", NSNull())),
            ("an answer", false, false, end.with("answer", "I began.")),
            ("no answer stated", false, false, end.without("answer")),
            ("not aborted", false, false, end.with("isAborted", false)),
            ("not said to be aborted", false, false, end.without("isAborted")),
            ("the cancel was refused", true, false, end),
            ("the cancel went through and the turn answered", false, true, .turnComplete("All of it.", "turn-9")),
        ]
        for row in rows {
            try Self.plugin { plugin in
                plugin.deliverAndCancel("turn-9")
                plugin.entered(Self.reply)
                if row.isRejected { plugin.fail("turn.abort") }
                if row.isResolved { plugin.settle("turn.abort", with: plugin.nothing) }
                let hearing = plugin.hear(row.end)
                #expect(hearing.isPassedOn && hearing.story == ["log " + Fixed.ranLate] + Self.passed, "\(row.label): \(hearing.story)")
                Self.expectNeverStarted(plugin, row.label)
                #expect(plugin.hear(.turnStart(Self.reply, "turn-11")).story == [Line.busy] + Self.passed, "\(row.label): the watch has ended")
            }
        }
        // A cancel that throws at once.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.clock += Self.tooLate
            plugin.mode("turn.abort", "throw")
            #expect(plugin.hear(.turnStart(Self.reply, "turn-9")).isPassedOn)
            #expect(plugin.hear(end).story == ["log " + Fixed.ranLate] + Self.passed)
        }
    }

    /// A cancel that cannot be made: no such call, a text in its place, and
    /// nothing at all where the call would be.
    static let missingCancels: [(label: String, script: String)] = [
        ("no cancel", "{}"), ("a cancel that is a text", "{ abort: 'abort' }"), ("no turn at all", "undefined"),
    ]

    /// Wherever the cancel is asked for, one that cannot be made is a refused
    /// one: the reply is not confirmed, the event is passed on, and the
    /// turn's end is told as not cancelled in time, whatever that end says.
    @Test func aCancelThatCannotBeMadeIsToldAsNotCancelled() throws {
        typealias Row = (label: String, trip: ReplyFrames.TripCode, run: (Plugin) -> [Plugin.Hearing])
        var rows: [Row] = [
            ("the start", .late, { $0.clock += Self.tooLate; return [$0.hear(.turnStart(Self.reply, "turn-9"))] }),
            ("the settle", .kept, { plugin in
                let start = plugin.hear(.turnStart("rewritten words", "turn-9"))
                #expect(plugin.entered("rewritten words").isEmpty)
                return [start]
            }),
        ]
        for failure in Plugin.Failure.allCases {
            rows.append(("the start hook's failure, \(failure)", .late, { plugin in
                let heard = plugin.hear(.hearing(Self.reply))
                return [heard, plugin.hear(.turnStart(Self.reply, "turn-9"), failing: failure)]
            }))
        }
        let ends: [Event] = [.cancelledTurn("turn-9"), .turnComplete("All of it.", "turn-9")]
        for (missing, script) in Self.missingCancels {
            for row in rows {
                for end in ends {
                    let label = "\(missing), \(row.label)"
                    try Self.plugin { plugin in
                        plugin.replaceAbort(script)
                        plugin.beginAndDeliver()
                        for hearing in row.run(plugin) { #expect(hearing.isPassedOn && !hearing.isSkipped, "\(label)") }
                        #expect(plugin.cancels().isEmpty, "vacuity: \(label)")
                        #expect(plugin.trips == [Line.trip(row.trip)] && plugin.shown() == [Fixed.trip], "\(label): \(plugin.trips)")
                        let told = plugin.hear(end)
                        #expect(told.isPassedOn && told.story == ["log " + Fixed.ranLate] + Self.passed, "\(label): \(told.story)")
                        plugin.entered(Self.reply)
                        #expect(!plugin.shown().contains(Fixed.cancelled), "\(label): told as cancelled")
                        Self.expectNeverStarted(plugin, label)
                        #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "\(label)")
                    }
                }
            }
        }
    }

    // MARK: - A call that settled with no start

    @Test func aCallThatSettlesWithNoStartIsNotConfirmed() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.entered(Self.reply).map(\.description) == Self.tripped(.mismatch))
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
            Self.expectNeverStarted(plugin, "no start")
        }
    }

    @Test func aRunningTurnWithTheSettledTextIsCancelled() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart("rewritten words", "turn-5"))
            #expect(plugin.trips == [Line.trip(.kept)])
            #expect(plugin.entered("rewritten words").map(\.description) == ["cancel turn-5"], "and no second trip")
            #expect(plugin.hear(.cancelledTurn("turn-5")).story == ["log " + Fixed.cancelled] + Self.passed)
            #expect(plugin.hear(.turnStart("rewritten words", "turn-6")).story == [Line.busy] + Self.passed, "the watch has ended")
        }
    }

    @Test func onlyATurnWithTheSettledTextIsCancelled() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart(Self.otherText, "turn-5"))
            #expect(plugin.entered("rewritten words").isEmpty)
            #expect(plugin.cancels().isEmpty)
        }
    }

    @Test func theWatchStaysOnUntilALaterStartIsCancelled() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered(Self.reply)
            for turn in 0..<20 {
                plugin.clock += 60_000
                #expect(plugin.hear(.turnStart("words \(turn)", "turn-\(turn)")).story == [Line.busy] + Self.passed)
                plugin.hear(.turnComplete("Done.", "turn-\(turn)"))
            }
            #expect(plugin.hear(.turnStart(Self.reply, "turn-50")).story == ["cancel turn-50", Line.busy] + Self.passed)
            plugin.hear(.cancelledTurn("turn-50"))
            #expect(plugin.hear(.turnStart(Self.reply, "turn-51")).story == [Line.busy] + Self.passed, "the watch has ended")
            #expect(plugin.cancels() == ["turn-50"])
        }
        // Inside the window too, once another turn began.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered(Self.reply)
            plugin.hear(.turnStart(Self.otherText, "turn-1"))
            #expect(plugin.hear(.turnStart(Self.reply, "turn-2")).story.first == "cancel turn-2")
        }
        // One more, also when another turn began before the first one's end.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered(Self.reply)
            plugin.clock += Self.tooLate
            plugin.hear(.turnStart(Self.reply, "turn-1"))
            plugin.hear(.turnStart(Self.otherText, "turn-2"))
            plugin.hear(.cancelledTurn("turn-1"))
            #expect(plugin.hear(.turnStart(Self.reply, "turn-3")).story == [Line.busy] + Self.passed)
        }
    }

    /// A result goes to the link its reply came on, and a report to the link
    /// that is open.
    @Test func aLineGoesToTheLinkItIsFor() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.giveExit()
            plugin.hear(.turnComplete("", "turn-9", reason: "error"))
            #expect(plugin.opened == 2)
            let before: Int = plugin.count
            plugin.dropped()
            #expect(plugin.lines(since: before).isEmpty, "a drop is not told on another link")
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.startAsExpected()
            plugin.giveExit()
            plugin.hear(.turnComplete("", "turn-9", reason: "error"))
            #expect(plugin.opened == 2)
            let before: Int = plugin.count
            plugin.entered(Self.reply)
            #expect(plugin.lines(since: before).isEmpty, "a start is not told on another link")
            #expect(plugin.shown() == [Fixed.delivered])
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.giveExit()
            plugin.hear(.turnComplete("", "turn-9", reason: "error"))
            #expect(plugin.opened == 2)
            #expect(plugin.hear(.turnStart(Self.reply)).story.first == "cancel turn-1")
            #expect(plugin.trips == [Line.trip(.late)], "the report goes to the open link")
        }
    }

    @Test func oneLinkOpensAtATime() throws {
        try Self.plugin { plugin in
            plugin.mode("process.open", "hold")
            plugin.begin()
            plugin.hear(.turnComplete())
            #expect(plugin.held("process.open") == 1 && plugin.calls("env.get") == 1)
        }
    }

    /// The first cancelled turn's end ends the watch, also with a second one
    /// still open.
    @Test func theFirstCancelledTurnsEndEndsTheWatch() throws {
        try Self.plugin { plugin in
            plugin.deliverAndCancel("turn-1")
            plugin.entered(Self.reply)
            #expect(plugin.hear(.turnStart(Self.reply, "turn-2")).story.first == "cancel turn-2")
            plugin.hear(.cancelledTurn("turn-1"))
            #expect(plugin.hear(.hearing(Self.reply)).isPassedOn, "the watch has ended")
        }
    }

    @Test func aStartRightAfterTheSettleIsNeverReportedAsStarted() throws {
        for isHeard in [true, false] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                if isHeard { plugin.hear(.hearing(Self.reply)) }
                plugin.entered(Self.reply)
                plugin.clock += Self.onTime
                #expect(plugin.hear(.turnStart(Self.reply)).story == [Line.busy] + Self.passed)
                #expect(plugin.cancels().isEmpty)
                Self.expectNeverStarted(plugin, "after the settle")
                #expect(plugin.hear(.turnStart(Self.reply, "turn-2")).story == [Line.busy] + Self.passed, "the watch has ended")
            }
        }
    }

    @Test func aStartWithTheSettledTextIsCancelled() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered("rewritten words")
            #expect(plugin.hear(.turnStart("rewritten words", "turn-4")).story == ["cancel turn-4", Line.busy] + Self.passed)
        }
        // And one with the reply's own text.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered("rewritten words")
            plugin.clock += Self.tooLate
            #expect(plugin.hear(.turnStart(Self.reply, "turn-4")).story == ["cancel turn-4", Line.busy] + Self.passed)
        }
    }

    @Test func theCancelIsOnlyForARunningTurn() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart("rewritten words", "turn-5"))
            plugin.hear(.turnComplete("Done.", "turn-5"))
            #expect(plugin.entered("rewritten words").isEmpty)
            #expect(plugin.cancels().isEmpty)
        }
    }

    @Test func aTurnsEndAfterTheSettleCountsAsSomethingElse() throws {
        for event in [Event.turnComplete(), .stop, .prompt()] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.entered(Self.reply)
                plugin.hear(event)
                #expect(plugin.hear(.turnStart(Self.reply, "turn-4")).story.first == "cancel turn-4", "\(event.name)")
            }
        }
    }

    @Test func theCancelIsOnlyForTurnsBegunSinceTheCall() throws {
        try Self.plugin { plugin in
            plugin.begin()
            // The idle report needs a main turn's answer: idle alone makes
            // none, and no slot is ready before it.
            plugin.hear(.state("busy"))
            plugin.hear(.turnStart("rewritten words", "turn-0"))
            #expect(plugin.hear(.state("idle")).story == Self.passed)
            #expect(plugin.prepare(Self.first) == [Line.notReady(Self.first)])
            plugin.hear(.turnComplete("Done.", "turn-x"))
            #expect(plugin.hear(.state("idle")).story == [Line.turnEnd()] + Self.passed)
            plugin.prepare(Self.first)
            plugin.commit(Self.first)
            #expect(plugin.entered("rewritten words").map(\.description) == Self.tripped(.mismatch))
            #expect(plugin.cancels().isEmpty)
        }
    }

    @Test func theSettleRenewsNoExemption() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.entered(Self.reply)
            #expect(plugin.hear(.hearing(Self.reply)).isPassedOn)
            #expect(plugin.hear(.turnStart(Self.reply)).story == [Line.busy] + Self.passed, "the prompt hook's own pass is no other event")
            #expect(plugin.cancels().isEmpty)
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.state("busy"))
            plugin.entered(Self.reply)
            plugin.hear(.state("busy"))
            #expect(plugin.hear(.turnStart(Self.reply, "turn-4")).story.first == "cancel turn-4", "a second busy is another event")
        }
    }

    // MARK: - A reply that was dropped

    @Test func aDroppedReplyIsReportedWithItsReason() throws {
        for isRejected in [false, true] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                let acts: [Plugin.Act] = isRejected ? plugin.fail("prompt.submit") : plugin.dropped()
                #expect(Plugin.story(acts) == [Line.dropped(Self.first, isRejected ? .failed : .refused)])
                #expect(plugin.shown().isEmpty)
                #expect(plugin.hear(.hearing(Self.reply)).story == Self.passed, "the watch has ended")
                #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)], "nothing else was heard")
            }
        }
        // A call that throws at once is one that failed.
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            plugin.mode("prompt.submit", "throw")
            #expect(plugin.commit(Self.first).last == Line.dropped(Self.first, .failed))
            #expect(plugin.prepare(Self.second) == [Line.ready(Self.second)])
        }
    }

    @Test func aDropAfterItWasHeldBackSaysNothingMore() throws {
        for isRejected in [false, true] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.hear(.turnStart(Self.otherText))
                #expect((isRejected ? plugin.fail("prompt.submit") : plugin.dropped()).isEmpty)
                #expect(plugin.hear(.hearing(Self.reply)).story == Self.passed, "the watch has ended")
                #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
            }
        }
    }

    @Test func aDropAfterAPassedStartIsNotConfirmed() throws {
        for isRejected in [false, true] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.startAsExpected()
                let acts: [Plugin.Act] = isRejected ? plugin.fail("prompt.submit") : plugin.dropped()
                #expect(Plugin.story(acts) == Self.tripped(.mismatch))
                Self.expectNeverStarted(plugin, "dropped")
            }
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.hear(.turnStart(Self.reply))
                #expect((isRejected ? plugin.fail("prompt.submit") : plugin.dropped()).isEmpty, "a trip went out before")
            }
        }
    }

    @Test func aDropAfterARefusalSaysNothingMore() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.clock += Self.tooLate
            #expect(plugin.hear(.hearing(Self.reply)).isBlocked)
            #expect(plugin.trips == [Line.trip(.kept)])
            #expect(plugin.dropped().isEmpty)
            #expect(plugin.hear(.hearing(Self.reply)).story == Self.passed, "the watch has ended")
        }
    }

    @Test func aDropAfterThePromptWasPassedIsReported() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.hearing(Self.reply))
            #expect(Plugin.story(plugin.dropped()) == [Line.dropped(Self.first, .refused)])
            #expect(plugin.trips.isEmpty && plugin.shown().isEmpty)
        }
    }

    // MARK: - How long the watch lasts

    static var lastingItems: [(String, (Plugin) -> Void)] {
        [
            ("a long time", { $0.clock += 100 * Plugin.startWindow }),
            ("twenty turns", { plugin in
                for turn in 0..<20 {
                    plugin.hear(.turnStart("words \(turn)", "turn-\(turn)"))
                    plugin.hear(.turnComplete("Done.", "turn-\(turn)"))
                }
            }),
            ("a cancel", { _ = $0.story(of: Line.cancel(first)) }),
            ("a goodbye", { _ = $0.story(of: Line.bye) }),
            ("the helper's end", { $0.giveExit() }),
            ("no armed file", { $0.value("fs.exists", false) }),
            ("the session's end", { $0.hear(.end) }),
        ]
    }

    @Test func nothingButTheSettleEndsTheWatch() throws {
        for isAtPromptHook in [false, true] {
            // Each alone, after the window, and all in one row.
            var sequences: [(String, [(Plugin) -> Void])] = Self.lastingItems.map { item in
                (item.0, [{ $0.clock += Self.tooLate }, item.1])
            }
            sequences.append(("all of them", Self.lastingItems.map(\.1)))
            for (label, steps) in sequences {
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    let opened: Int = plugin.count
                    for step in steps { step(plugin) }
                    let before: Int = plugin.count
                    if isAtPromptHook {
                        #expect(plugin.hear(.hearing(Self.reply)).isBlocked, "\(label)")
                    } else {
                        let start = plugin.hear(.turnStart(Self.reply, "turn-90"))
                        #expect(start.isPassedOn && start.acts.first?.description == "cancel turn-90", "\(label): \(start.story)")
                    }
                    #expect(plugin.calls("fs.exists", since: opened) == 0 && plugin.opened == 1, "\(label): no helper is opened")
                    if label == "all of them" {
                        #expect(!plugin.acts(since: before).contains { $0.name.hasPrefix("process.") }, "\(label)")
                    }
                }
            }
        }
    }

    @Test func noSlotIsReadyWhileACallIsOpen() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
        }
        // Also with a new idle report in between.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.startAsExpected()
            plugin.hear(.turnComplete("Done.", "turn-1"))
            #expect(plugin.hear(.state("idle")).story == [Line.turnEnd()] + Self.passed)
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
        }
    }

    @Test func afterATripNoHelperIsOpened() throws {
        let events: [(String, [Event])] = [("another start", [.sessionStart]), ("a turn's end", [.turnComplete()]),
                                           ("a load", [.load, .sessionStart, .turnComplete()])]
        for (label, heard) in events {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.hear(.turnStart(Self.otherText))
                plugin.dropped()
                plugin.value("fs.exists", false)
                plugin.giveExit()
                plugin.value("fs.exists", true)
                let before: Int = plugin.count
                for event in heard { plugin.hear(event) }
                plugin.report()
                #expect(plugin.opened == 1 && plugin.calls("fs.exists", since: before) == 0, "\(label)")
                #expect(!plugin.lines(since: before).contains { $0.hasPrefix("{\"frame\":\"ready\"") }, "\(label)")
            }
        }
        // A trip while the link is opening gives that link up.
        for call in ["session.id", "process.open"] {
            try Self.plugin { plugin in
                plugin.mode(call, "hold")
                plugin.begin()
                plugin.hear(.command(origin: Event.own))
                plugin.settle(call, with: call == "process.open" ? nil : Plugin.session)
                #expect(plugin.lines().isEmpty, "\(call)")
                #expect(plugin.calls("process.close") == plugin.opened, "\(call)")
            }
        }
    }

    @Test func afterATripNoSlotIsReadyOnTheOpenLink() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart(Self.otherText))
            plugin.dropped()
            #expect(plugin.report().story == [Line.turnEnd()] + Self.passed)
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "and it is not waited for")
            #expect(plugin.prepare(Self.third) == [Line.notReady(Self.third)])
        }
        // With a link that fails.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.turnStart(Self.otherText))
            plugin.mode("process.send", "throw")
            #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)])
        }
    }

    // MARK: - The plugin's own prompt

    @Test func theOwnPromptGoesOnAndIsNotToldAsAnother() throws {
        try Self.plugin { plugin in
            plugin.begin()
            plugin.report()
            plugin.prepare(Self.first)
            let hearing = plugin.giveLine(Line.commit(Self.first), steps: 0, then: .prompt(origin: Event.own))
            #expect(hearing.isPassedOn)
            #expect(hearing.story == Self.passed + [Line.dropped(Self.first, .notClean)], "it burns: \(hearing.story)")
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            let hearing = plugin.hear(.prompt(Self.reply, origin: Event.own))
            #expect(hearing.isPassedOn && hearing.story == Self.passed, "\(hearing.story)")
            plugin.startAsExpected()
            #expect(plugin.entered(Self.reply).map(\.description) == [Line.started(Self.first), Self.deliveredShown])
        }
    }

    // MARK: - The fixed texts

    @Test func everyTextShownIsAFixedOne() throws {
        let secret = "word-for-nobody"
        var shown: Set<String> = []
        var answers: Set<String> = []
        func world(_ body: (Plugin) -> Void) throws {
            try Self.plugin { plugin in
                plugin.value("session.id", "id-for-nobody")
                plugin.begin()
                plugin.report("answer-for-nobody")
                plugin.prepare(Self.first)
                plugin.commit(Self.first, secret)
                body(plugin)
                shown.formUnion(plugin.shown())
                for line in plugin.trips + plugin.lines().filter({ $0.contains("\"result\"") }) {
                    #expect(!line.contains("for-nobody"), "\(line)")
                }
            }
        }
        try world { plugin in
            plugin.hear(.hearing(secret))
            plugin.hear(.turnStart(secret, "turn-for-nobody"))
            plugin.entered(secret)
        }
        for end in [Event.cancelledTurn("turn-for-nobody"), .turnComplete("words-for-nobody", "turn-for-nobody")] {
            try world { plugin in
                plugin.clock += Self.tooLate
                answers.insert(plugin.hear(.hearing(secret)).answer)
                answers.insert(plugin.hear(.hearing(secret), failing: .atOnce).answer)
                plugin.hear(.turnStart(secret, "turn-for-nobody"))
                plugin.entered(secret)
                plugin.hear(end)
            }
        }
        try world { answers.insert($0.hear(.command(secret, origin: Event.own)).answer) }
        try world { answers.insert($0.hear(.command(secret, origin: Event.own), failing: .limit).answer) }
        #expect(shown == Set(Fixed.logged))
        #expect(answers == [Plugin.blockAnswer, Plugin.inPlaceAnswer])
    }

    // MARK: - The prompt hook

    @Test func withNothingWatchedEveryPromptGoesOnUnread() throws {
        for isHeardFirst in [true, false] {
            try Self.plugin { plugin in
                if !isHeardFirst {
                    plugin.begin()
                    plugin.report()
                    plugin.prepare(Self.first)
                }
                for text in [Self.otherText, Self.reply, ""] {
                    let hearing = plugin.hear(.hearing(text))
                    #expect(hearing.isPassedOn && hearing.story == Self.passed, "\(hearing.story)")
                }
                #expect(plugin.hear(Event.hearing(Self.reply).failing(at: "prompt")).isPassedOn, "it is not even read")
                #expect(!plugin.hear(Event.hearing(Self.reply).failing(at: "prompt")).isFailed)
                if isHeardFirst { #expect(plugin.rootReads == 0) }
                // The hook keeps nothing of them: the slot is as it was.
                if !isHeardFirst { #expect(plugin.commit(Self.first).count == 1 && plugin.held("prompt.submit") == 1) }
            }
        }
    }

    @Test func anotherTextGoesOnAndCountsAsSomethingElse() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            for text in [Self.otherText, Self.reply + " ", String(Self.reply.dropLast()), Self.reply.uppercased(), "",
                         Self.reply.decomposedStringWithCanonicalMapping] {
                let hearing = plugin.hear(.hearing(text))
                #expect(hearing.isPassedOn && hearing.story == Self.passed, "\(hearing.story)")
            }
            #expect(plugin.hear(.hearing(Self.reply)).isBlocked, "and the reply is refused after it")
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.clock += Self.tooLate
            let hearing = plugin.hear(.hearing(Self.otherText))
            #expect(hearing.isPassedOn && hearing.story == ["next"] + Self.tripped(.kept) + ["return"], "\(hearing.story)")
        }
    }

    @Test func theRepliesFirstHearingInTimeIsPassed() throws {
        for moment in [0, Self.onTime] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.clock += moment
                let hearing = plugin.hear(.hearing(Self.reply))
                #expect(hearing.isPassedOn && hearing.story == Self.passed, "\(hearing.story)")
                #expect(plugin.hear(.turnStart(Self.reply)).story == [Line.busy] + Self.passed)
                #expect(plugin.entered(Self.reply).map(\.description) == [Line.started(Self.first), Self.deliveredShown])
            }
        }
    }

    typealias Refusal = (label: String, before: (Plugin) -> Void, story: [String])

    /// What makes the prompt hook refuse the reply's text, and what the
    /// hearing itself then says.
    static var refusals: [Refusal] {
        [
            ("something else first", { $0.hear(.turnComplete()) }, tripped(.kept)),
            ("too late", { $0.clock += tooLate }, tripped(.kept)),
            ("held back, told before", { $0.clock += tooLate; $0.hear(.turnComplete()) }, []),
            ("a second hearing", { $0.hear(.hearing(reply)) }, tripped(.kept)),
            ("a second hearing after the start", { $0.startAsExpected() }, tripped(.mismatch)),
            ("before its time", { $0.clock -= 1 }, tripped(.kept)),
        ]
    }

    @Test func anyOtherHearingOfTheReplyIsRefused() throws {
        for row in Self.refusals {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                row.before(plugin)
                let hearing = plugin.hear(.hearing(Self.reply))
                #expect(hearing.isBlocked, "\(row.label): \(hearing.answer), at once: \(hearing.isDirect)")
                #expect(hearing.story == row.story + ["return"], "\(row.label): \(hearing.story)")
                #expect(plugin.cancels().isEmpty && plugin.trips.count == 1 && plugin.shown() == [Fixed.trip], "\(row.label)")
                #expect(plugin.prepare(Self.second) == [Line.notReady(Self.second)], "\(row.label)")
                // Again: the same answer, and nothing more is said.
                let again = plugin.hear(.hearing(Self.reply))
                #expect(again.isBlocked && again.story == ["return"], "\(row.label): \(again.story)")
            }
        }
    }

    @Test func aFailedPromptHookRefusesTheReply() throws {
        let orders: [Refusal] = Self.refusals + [("in order", { _ in }, Self.tripped(.kept))]
        for row in orders {
            for failure in [Plugin.Failure.atOnce, .atFirstRead, .limit] {
                try Self.plugin { plugin in
                    plugin.beginAndDeliver()
                    row.before(plugin)
                    let hearing = plugin.hear(.hearing(Self.reply), failing: failure)
                    #expect(hearing.isBlocked && !hearing.isSkipped, "\(row.label), \(failure): \(hearing.answer)")
                    #expect(hearing.story.filter { $0 != "return" } == row.story, "\(row.label), \(failure): \(hearing.story)")
                    #expect(plugin.trips.count == 1 && plugin.shown() == [Fixed.trip], "\(row.label), \(failure)")
                }
            }
        }
    }

    @Test func aFailedPromptHookPassesEverythingElseOn() throws {
        for failure in Plugin.Failure.allCases {
            try Self.plugin { plugin in
                plugin.begin()
                #expect(plugin.hear(.hearing(Self.reply), failing: failure).isPassedOn, "\(failure): no watch")
            }
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                let hearing = plugin.hear(.hearing(Self.otherText), failing: failure)
                #expect(hearing.isPassedOn && !hearing.isSkipped, "\(failure): another text")
                #expect(plugin.hear(.hearing(Self.reply)).isBlocked, "\(failure): it counts as something else")
            }
        }
        // It was passed on already.
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            let hearing = plugin.hear(.hearing(Self.reply), failing: .afterwards)
            #expect(hearing.isPassedOn && !hearing.isSkipped && plugin.trips.isEmpty)
        }
    }

    @Test func aHearingIsJudgedWhoeverItIsFor() throws {
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            #expect(plugin.hear(.hearing(Self.reply, isAgents: true)).isPassedOn)
            #expect(plugin.hear(.hearing(Self.reply, isAgents: true)).isBlocked)
        }
        for row in Self.refusals {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                row.before(plugin)
                let hearing = plugin.hear(.hearing(Self.reply, isAgents: true))
                #expect(hearing.isBlocked && hearing.story == row.story + ["return"], "\(row.label): \(hearing.story)")
            }
        }
    }

    @Test func theRefusalNeedsNoHelper() throws {
        let losses: [(String, (Plugin) -> Void)] = [
            ("the helper ended", { $0.giveExit() }), ("a goodbye", { _ = $0.story(of: Line.bye) }),
            ("a send that throws", { $0.mode("process.send", "throw") }), ("a send that rejects", { $0.mode("process.send", "reject") }),
            ("a line that throws", { $0.mode("ui.log", "throw") }), ("everything throws", { $0.breakEverything("throw") }),
        ]
        for (label, lose) in losses {
            for failure in [nil, Plugin.Failure.atOnce, .limit] {
                for row in Self.refusals {
                    try Self.plugin { plugin in
                        plugin.beginAndDeliver()
                        lose(plugin)
                        row.before(plugin)
                        let before: Int = plugin.count
                        let hearing = plugin.hear(.hearing(Self.reply), failing: failure)
                        #expect(hearing.isBlocked && !hearing.isSkipped, "\(label), \(row.label): \(hearing.answer)")
                        #expect(plugin.lines(since: before).count <= 1, "\(label), \(row.label): no second try")
                        #expect(plugin.calls("process.open", since: before) == 0, "\(label), \(row.label): no helper for it")
                        #expect(plugin.shown() == [Fixed.trip], "\(label), \(row.label)")
                    }
                }
            }
        }
    }

    @Test func aPassedPromptDoesNotSpareALateStart() throws {
        for moment in [Self.tooLate, 100 * Self.onTime] {
            try Self.plugin { plugin in
                plugin.beginAndDeliver()
                plugin.hear(.hearing(Self.reply))
                plugin.clock += moment
                let start = plugin.hear(.turnStart(Self.reply))
                #expect(start.story == Self.cancelledStart("turn-1", Self.tripped(.late)), "\(start.story)")
                plugin.entered(Self.reply)
                Self.expectNeverStarted(plugin, "late")
            }
        }
        try Self.plugin { plugin in
            plugin.beginAndDeliver()
            plugin.hear(.hearing(Self.reply))
            plugin.hear(.receive)
            #expect(plugin.hear(.turnStart(Self.reply)).story.first == "cancel turn-1")
            #expect(plugin.trips == [Line.trip(.late)])
        }
    }

    // MARK: - Any order at all

    /// Words of prompts and answers that are nobody's reply.
    static let canary = "not-for-the-record"
    static let seed: UInt64 = 0x8B17_F4A9_0001

    /// One seeded sequence of events, lines, failures and settles.
    static func run(_ plugin: Plugin, _ random: inout ReplyFramesTests.SplitMix, steps: Int) {
        func pick<Element>(_ list: [Element]) -> Element { list[Int(random.next() % UInt64(list.count))] }
        let replies: [String] = [reply, "yes", "no, the other one"]
        let slots: [ReplyFrames.Slot] = [first, second, third, slot(0x44), slot(0x55), slot(0x66)]
        let texts: [String] = [canary + " one", canary + " two"]
        var turn = 0
        var isTripped = false
        plugin.begin()
        for _ in 0..<steps {
            let before: Int = plugin.count
            let roll: UInt64 = random.next() % 100
            var hearing: Plugin.Hearing?
            var isWatchedText = false
            let failure: Plugin.Failure? = random.next() % 12 == 0 ? pick(Plugin.Failure.allCases) : nil
            switch roll {
            case 0..<14:
                turn += 1
                isWatchedText = random.next() % 2 == 0
                hearing = plugin.hear(.turnStart(isWatchedText ? pick(replies) : pick(texts), "turn-\(turn)",
                                                 agent: random.next() % 6 == 0 ? "agent-7" : nil), failing: failure)
            case 14..<26:
                let id = "turn-\(max(0, turn - Int(random.next() % 3)))"
                hearing = plugin.hear(pick([.turnComplete(canary + " answer", id), .turnComplete("", id, reason: "error"), .cancelledTurn(id)]))
            case 26..<40:
                hearing = plugin.hear(.state(pick(["idle", "idle", "busy", "waiting"])))
            case 40..<50:
                isWatchedText = random.next() % 2 == 0
                hearing = plugin.hear(.hearing(isWatchedText ? pick(replies) : pick(texts), isAgents: random.next() % 3 == 0), failing: failure)
                if let hearing, !isWatchedText {
                    #expect(hearing.isPassedOn, "another text: \(hearing.answer)")
                }
            case 50..<56:
                hearing = plugin.hear(pick([.prompt(canary), .prompt(canary, origin: Event.otherPlugin), .prompt(pick(replies), origin: Event.own)]))
            case 56..<58:
                hearing = plugin.hear(.command(canary, origin: random.next() % 4 == 0 ? Event.own : Event.composer))
            case 58..<61:
                hearing = plugin.hear(pick([.stop, .receive, .load, .end, .sessionStart]))
            case 61..<67:
                plugin.report(canary + " answer")
            case 67..<87:
                let slot: ReplyFrames.Slot = pick(slots)
                let text: String = pick(replies)
                if random.next() % 2 == 0 { plugin.report(canary + " answer") }
                plugin.prepare(slot)
                let submitted: Int = plugin.held("prompt.submit")
                if random.next() % 8 != 0 { plugin.commit(slot, text) }
                if random.next() % 2 == 0 {
                    plugin.hear(.hearing(text))
                    turn += 1
                    plugin.hear(.turnStart(text, "turn-\(turn)"))
                    if plugin.held("prompt.submit") > submitted && random.next() % 2 == 0 { plugin.entered(text) }
                }
            case 87..<89:
                switch random.next() % 3 {
                case 0: plugin.giveExit()
                case 1: plugin.rejectRead()
                default: plugin.giveLine(Line.bye)
                }
            case 89..<90:
                if plugin.held("turn.abort") > 0 { plugin.fail("turn.abort") }
            default:
                if plugin.held("prompt.submit") > 0 {
                    switch random.next() % 5 {
                    case 0: plugin.dropped()
                    case 1: plugin.fail("prompt.submit")
                    case 2: plugin.entered(pick(replies))
                    default: plugin.entered(replies[0])
                    }
                }
            }
            plugin.clock += pick([0, 0, 1, 40, 300, 700, 2_500])
            if let hearing { #expect(hearing.isAnswered && hearing.isSameEvent, "an event was left without an answer") }
            // A session that is not idle is never as reported.
            #expect(!plugin.holds("isClean && state !== 'idle'"), "clean and not idle")
            let lines: [String] = plugin.lines(since: before)
            if isTripped {
                #expect(plugin.calls("process.open", since: before) == 0 && plugin.calls("prompt.submit", since: before) == 0)
                #expect(!lines.contains { $0.contains("\"ready\"") || $0.contains("\"started\"") || $0.contains("\"trip\"") }, "\(lines)")
                #expect(!plugin.shown(since: before).contains(Fixed.delivered))
            }
            isTripped = isTripped || plugin.shown(since: before).contains(Fixed.trip) || lines.contains(Line.trip(.command))
        }
    }

    @Test func inAnyOrderThereIsOneTripAtMost() throws {
        var random = ReplyFramesTests.SplitMix(state: Self.seed)
        var trips = 0
        var started = 0
        for _ in 0..<300 {
            try Self.plugin { plugin in
                Self.run(plugin, &random, steps: 50)
                #expect(plugin.trips.count <= 1, "\(plugin.trips)")
                #expect(plugin.shown().filter { $0 == Fixed.trip }.count <= 1)
                trips += plugin.trips.count
                started += plugin.lines().filter { $0.contains("\"started\"") }.count
            }
        }
        #expect(trips > 60 && started > 30, "vacuity: \(trips) trips, \(started) started")
    }

    @Test func inAnyOrderNobodyElsesWordsLeaveThePlugin() throws {
        var random = ReplyFramesTests.SplitMix(state: Self.seed + 1)
        var blocked = 0
        for _ in 0..<300 {
            try Self.plugin { plugin in
                Self.run(plugin, &random, steps: 50)
                let acts: [Plugin.Act] = plugin.acts()
                // No tail was asked for, so not even an answer's words left.
                #expect(!acts.contains { $0.detail.contains(Self.canary) }, "\(acts.filter { $0.detail.contains(Self.canary) }.prefix(2))")
                blocked += plugin.blockedCount
            }
        }
        #expect(blocked > 100, "vacuity: \(blocked) refusals")
    }
}

// MARK: - Steps

private extension ReplyPluginHarness {
    typealias Line = ReplyPluginModTests.Line

    func begin() { hear(.sessionStart) }

    /// A whole answered turn, and the change to idle.
    @discardableResult
    func report(_ answer: Any = "Done.") -> Hearing {
        hear(.state("busy"))
        hear(.turnStart(ReplyPluginModTests.otherText, "turn-r"))
        hear(.turnComplete(answer, "turn-r"))
        return hear(.state("idle"))
    }

    @discardableResult
    func story(of line: String) -> [String] { Self.story(giveLine(line)) }

    @discardableResult
    func prepare(_ slot: ReplyFrames.Slot) -> [String] { story(of: Line.prepare(slot)) }

    @discardableResult
    func commit(_ slot: ReplyFrames.Slot, _ text: String = ReplyPluginModTests.reply) -> [String] { story(of: Line.commit(slot, text)) }

    /// An open link, an idle report, and the reply submitted.
    func beginAndDeliver() {
        begin()
        report()
        prepare(ReplyPluginModTests.first)
        // The start window counts from the submission, not from the ready.
        clock += 1_500
        commit(ReplyPluginModTests.first)
        #expect(held("prompt.submit") == 1, "the reply was not submitted")
    }

    /// The prompt hook hears the reply and its turn begins.
    func startAsExpected() {
        hear(.hearing(ReplyPluginModTests.reply))
        hear(.turnStart(ReplyPluginModTests.reply))
    }

    /// The reply's turn ends with an answer, and the session gets idle.
    func finishTurn(_ id: String) {
        hear(.state("busy"))
        hear(.turnComplete("Done.", id))
        #expect(hear(.state("idle")).story == [Line.turnEnd()] + ReplyPluginModTests.passed)
    }

    /// The reply's turn begins too late, and is cancelled.
    func deliverAndCancel(_ id: String) {
        beginAndDeliver()
        clock += ReplyPluginModTests.tooLate
        #expect(hear(.turnStart(ReplyPluginModTests.reply, id)).story.first == "cancel " + id)
    }

    var trips: [String] { lines().filter { $0.hasPrefix("{\"frame\":\"trip\"") } }
}
