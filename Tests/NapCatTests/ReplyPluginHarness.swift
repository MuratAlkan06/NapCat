// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import JavaScriptCore
@testable import NapCat
@testable import NapCatWire
import Testing

/// The reply plugin's module in a JavaScriptCore context of its own. Test
/// support only: `ReplyPluginModTests` and `ReplyPluginStructureTests` use it.
///
/// The committed file is loaded by path, its one `export` is taken off, and
/// it is evaluated in a fresh context. What Claude Code would hand it, `on`
/// and `$`, is a recorder: each call is noted in order and answered with a
/// scripted value, at once or when the test says so. A read answers one
/// piece at a time, as the test gives it. The clock is the test's. There is
/// no timer and no decoder. A hook that fails is followed by its `.catch`,
/// which gets the same event, `next.called` and `next.error`; without one the
/// hook is skipped.
final class ReplyPluginHarness {
    // MARK: - Fixed values

    static let folder = "Resources/claude/plugins/napcat"
    static let modulePath = folder + "/hooks/register.js"
    static let pluginRoot = "/Applications/NapCat.app/Contents/Resources/claude/plugins/napcat"
    static let helperPath = "/Applications/NapCat.app/Contents/MacOS/napcat-link"
    static let armedFile = "Library/Application Support/NapCat/approvals/napcat-reply-armed"
    static let home = "/Users/someone/home"
    static let session = "abc123"
    /// How soon after the submission its turn has to begin, in milliseconds.
    static let startWindow: Double = 600
    /// How long a slot stays ready, in milliseconds.
    static let readyWindow: Double = 2_000

    /// The lines the plugin may show, word for word.
    enum Fixed {
        static let delivered = "A reply started this turn."
        static let trip = "A reply was not confirmed in this session. This session takes no more replies."
        static let cancelled = "A reply's turn was cancelled as it began. Close this session and start a new one."
        static let ranLate = "A reply's turn was not cancelled in time. Check what it did, "
            + "then close this session and start a new one."
        static let block = "NapCat: this text was not sent. It matches a reply that was not confirmed in this session."
        static let inPlace = "NapCat: a command in a reply was stopped. This session takes no more replies."
        /// The lines written with `$.ui.log`.
        static let logged = [delivered, trip, cancelled, ranLate]
    }

    /// The lowest version the plugin runs on, as the host states it.
    static var lowestVersion: String { version(ReplyLinkHost.lowestVersion) }
    static func version(_ numbers: [Int]) -> String { numbers.map(String.init).joined(separator: ".") }

    // MARK: - What is recorded

    /// One thing the module did: a call on `$`, a `next`, or a handler's
    /// return to its caller.
    struct Act: Decodable, CustomStringConvertible {
        let name: String
        /// The call's argument: the text for a send, the ID for a cancel,
        /// the one text for a log line, JSON for anything else.
        let detail: String
        let token: String
        /// How many arguments the call had.
        let count: Int
        /// Whether the call's own promise was given a rejection handler.
        let isGuarded: Bool

        var description: String {
            switch name {
            case "process.send": detail.hasSuffix("\n") ? String(detail.dropLast()) : "no line feed: " + detail
            case "process.close": "close " + token
            case "ui.log": "log " + detail
            case "turn.abort": "cancel " + detail
            case "next", "return": name
            default: detail.isEmpty ? name : name + " " + detail
            }
        }
    }

    /// One event as the module heard it, and what came of it.
    struct Hearing {
        let acts: [Act]
        /// Whether the event was answered.
        let isAnswered: Bool
        /// Whether the answer is the very value the hooks beneath gave.
        let isBeneaths: Bool
        /// Whether each `next` got the very event, unaltered.
        let isSameEvent: Bool
        /// Whether a handler failed, and whether the event was left without
        /// one.
        let isFailed: Bool
        let isSkipped: Bool
        /// Whether the answer was returned as it is, not as a promise.
        let isDirect: Bool
        let nextCount: Int
        /// The answer as JSON, for an answer that is the module's own.
        let answer: String

        /// The acts in words, without the reads.
        var story: [String] { ReplyPluginHarness.story(acts) }
        /// The event went on unchanged, once, and its answer came back.
        var isPassedOn: Bool { isAnswered && isBeneaths && isSameEvent && !isSkipped && nextCount == 1 }
        var isBlocked: Bool { isAnswered && isDirect && nextCount == 0 && answer == ReplyPluginHarness.blockAnswer }
    }

    static func story(_ acts: [Act]) -> [String] {
        acts.filter { $0.name != "process.read" }.map(\.description)
    }

    static let blockAnswer = "{\"block\":\"" + Fixed.block + "\"}"
    static let inPlaceAnswer = "{\"text\":\"" + Fixed.inPlace + "\",\"isTextDisplayOnly\":true}"

    // MARK: - Events

    struct Event {
        let name: String
        var members: [String: Any]
        /// A member whose reading fails.
        var unreadable: String?

        init(_ name: String, _ members: [String: Any] = [:], unreadable: String? = nil) {
            self.name = name
            self.members = members
            self.unreadable = unreadable
        }

        static var sessionStart: Event {
            Event("session.start", ["cwd": "/Users/someone/work", "surface": "terminal", "isInteractive": true])
        }
        static var load: Event { Event("session.load", ["messages": [Any]()]) }
        static var stop: Event { Event("session.stop", ["isTurnRunning": false, "source": "user", "via": "key"]) }
        static var end: Event { Event("session.end", ["reason": "other"]) }
        static var receive: Event { Event("session.receive", ["text": "word from elsewhere", "origin": ["kind": "peer"]]) }

        static func state(_ status: String) -> Event { Event("session.state", ["status": status]) }

        static func turnStart(_ text: String, _ id: String = "turn-1", agent: String? = nil) -> Event {
            var members: [String: Any] = ["text": text, "turnId": id]
            if let agent { members["agentId"] = agent }
            return Event("turn.start", members)
        }

        static func turnComplete(_ answer: Any = "Done.", _ id: String = "turn-0", reason: String = "answer", agent: String? = nil) -> Event {
            var members: [String: Any] = ["answer": answer, "turnId": id, "reason": reason, "durationMs": 40,
                                          "isAborted": reason == "aborted", "usage": ["output": 3]]
            if let agent { members["agentId"] = agent }
            return Event("turn.complete", members)
        }

        /// The end of a turn that was cancelled before any model answer.
        static func cancelledTurn(_ id: String) -> Event {
            Event("turn.complete", ["answer": "", "turnId": id, "reason": "aborted", "durationMs": 4, "isAborted": true])
        }

        static var composer: [String: Any] { ["kind": "composer"] }
        static let ownName = "napcat"
        static var own: [String: Any] { ["kind": "plugin", "name": ownName, "asUser": true] }
        static var otherPlugin: [String: Any] { ["kind": "plugin", "name": "another-plugin", "asUser": true] }

        static func prompt(_ text: String = "typed words", origin: [String: Any] = composer) -> Event {
            Event("prompt.submit", ["text": text, "origin": origin, "wait": true])
        }

        static func command(_ command: String = "help", origin: [String: Any] = composer) -> Event {
            Event("command.run", ["command": command, "args": "", "origin": origin])
        }

        static func hearing(_ text: String, isAgents: Bool = false) -> Event {
            var members: [String: Any] = ["prompt": text, "hook_event_name": "UserPromptSubmit"]
            if isAgents {
                members["agent_id"] = "agent-7"
                members["agent_type"] = "helper"
            }
            return Event("classic.UserPromptSubmit", members)
        }

        func without(_ member: String) -> Event {
            var event = self
            event.members[member] = nil
            return event
        }

        func with(_ member: String, _ value: Any) -> Event {
            var event = self
            event.members[member] = value
            return event
        }

        func failing(at member: String) -> Event {
            Event(name, members, unreadable: member)
        }
    }

    /// How a hook fails in a test.
    enum Failure: String, CaseIterable {
        /// It throws before it did anything.
        case atOnce = "throw"
        /// The first thing it reads of the event throws.
        case atFirstRead = "read"
        /// It outruns its limit before it did anything.
        case limit = "timeout"
        /// It outruns its limit after it did everything.
        case afterwards = "after"
    }

    // MARK: - The recorder

    /// The recorder's own script. It decides nothing: every answer is the
    /// test's.
    private static let recorder = #"""
    'use strict';
    const harness = (function () {
      const acts = [];
      const hooks = new Map();
      const registrations = [];
      const catches = [];
      const modes = {};
      const values = {};
      const held = {};
      const readers = new Map();
      const state = { now: 0, root: '', rootMode: 'value', rootReads: 0, opened: 0, everything: '', during: null, last: null };

      function note(name, detail, token, count) {
        const act = { name: name, detail: detail, token: token || '', count: count || 0, isGuarded: false };
        acts.push(act);
        return act;
      }
      function json(value) {
        const text = JSON.stringify(value);
        return text === undefined ? 'undefined' : text;
      }
      function answer(name, act, value) {
        const mode = state.everything || modes[name] || 'value';
        act.isGuarded = mode !== 'hold';
        if (mode === 'throw') throw new Error('scripted');
        if (mode === 'reject') return Promise.reject(new Error('scripted'));
        if (mode === 'value') return Promise.resolve(value);
        const promise = new Promise((resolve, reject) => {
          (held[name] = held[name] || []).push({ resolve: resolve, reject: reject, value: value });
        });
        promise.then = function (done, failed) {
          if (typeof failed === 'function') act.isGuarded = true;
          return Promise.prototype.then.call(promise, done, failed);
        };
        return promise;
      }
      function plain(name) {
        return function () {
          const count = arguments.length;
          return answer(name, note(name, count === 0 ? '' : json(arguments[0]), '', count), values[name]);
        };
      }
      function reader(token) {
        if (!readers.has(token)) readers.set(token, { pieces: [], waiter: null, isClosed: false });
        return readers.get(token);
      }

      const $ = {
        plugin: {
          get root() {
            state.rootReads += 1;
            if (state.rootMode === 'throw') throw new Error('scripted');
            return state.rootMode === 'missing' ? undefined : state.root;
          }
        },
        env: { get: plain('env.get') },
        fs: { exists: plain('fs.exists') },
        session: { surfaces: plain('session.surfaces'), info: plain('session.info'), id: plain('session.id'), version: plain('session.version') },
        ui: {
          log: function (text) {
            const isOne = arguments.length === 1 && typeof text === 'string';
            note('ui.log', isOne ? text : json(Array.from(arguments)), '', arguments.length);
            if (state.everything === 'throw' || modes['ui.log'] === 'throw') throw new Error('scripted');
          }
        },
        turn: {
          abort: function (argument) {
            const isOne = arguments.length === 1 && Object.keys(argument).join() === 'turnId';
            return answer('turn.abort', note('turn.abort', isOne ? String(argument.turnId) : json(Array.from(arguments)), '', arguments.length));
          }
        },
        prompt: {
          submit: function (argument) {
            const act = note('prompt.submit', json(argument), Object.keys(argument).sort().join(), arguments.length);
            if (state.during !== null) {
              const event = state.during;
              state.during = null;
              fire(event.name, event.event, '');
            }
            return answer('prompt.submit', act);
          }
        },
        process: {
          open: function (argument) {
            state.opened += 1;
            const act = note('process.open', json(argument), Object.keys(argument).join(), arguments.length);
            return answer('process.open', act, { token: 'child-' + state.opened, pid: 100 });
          },
          read: function (argument) {
            const from = reader(argument.token);
            note(from.waiter === null ? 'process.read' : 'a second reader', '', argument.token, arguments.length);
            if (state.everything === 'throw') throw new Error('scripted');
            if (state.everything === 'reject') return Promise.reject(new Error('scripted'));
            return new Promise((resolve, reject) => {
              from.waiter = { resolve: resolve, reject: reject };
              hand(from);
            });
          },
          send: function (argument) {
            const isPlain = Object.keys(argument).join() === 'token,text';
            const name = reader(argument.token).isClosed ? 'a send after the end' : 'process.send';
            const act = note(name, isPlain ? argument.text : json(argument), argument.token, arguments.length);
            return answer('process.send', act);
          },
          close: function (argument) {
            const act = note('process.close', '', argument.token, arguments.length);
            reader(argument.token).isClosed = true;
            return answer('process.close', act);
          }
        }
      };

      function hand(from) {
        if (from.waiter === null || from.pieces.length === 0) return;
        const waiter = from.waiter;
        from.waiter = null;
        const piece = from.pieces.shift();
        if (piece === null) waiter.reject(new Error('scripted'));
        else waiter.resolve(piece);
      }
      function give(token, piece) {
        const from = reader(token);
        from.pieces.push(piece);
        hand(from);
      }

      function on(name, handler) {
        const entry = { handler: arguments[arguments.length - 1], failed: null };
        registrations.push(name + '/' + arguments.length);
        hooks.set(name, entry);
        return {
          catch: function (failed) {
            catches.push(name);
            entry.failed = failed;
          }
        };
      }

      function snapshot(event) {
        try {
          return json(event);
        } catch (error) {
          return 'unreadable';
        }
      }

      // One event, as the module hears it. `failure` says how the hook fails.
      function fire(name, scripted, failure) {
        const hearing = { nextCount: 0, isSame: true, isAnswered: false, isFailed: false, isSkipped: false, isDirect: false, value: undefined };
        const beneath = { beneath: name };
        const before = snapshot(scripted);
        let isBroken = failure === 'read';
        const event = failure !== 'read' ? scripted : new Proxy(scripted, {
          get: function (target, key) {
            if (isBroken) {
              isBroken = false;
              throw new Error('scripted');
            }
            return target[key];
          }
        });
        let result = null;
        function run(given) {
          note('next', '', '', 1);
          hearing.nextCount += 1;
          if (given !== event || snapshot(scripted) !== before) hearing.isSame = false;
          if (result === null) result = Promise.resolve(beneath);
          return result;
        }
        const entry = hooks.get(name) || { handler: ($, e, next) => next(e), failed: null };
        function done(value) {
          hearing.isAnswered = true;
          hearing.value = value;
          hearing.isBeneaths = value === beneath;
          if (snapshot(scripted) !== before) hearing.isSame = false;
        }
        function skip() {
          hearing.isSkipped = true;
          done(beneath);
        }
        function call(handler, next, failed) {
          let answered;
          try {
            answered = handler($, event, next);
          } catch (error) {
            note('return', '', '', 0);
            failed('throw');
            return;
          }
          note('return', '', '', 0);
          hearing.isDirect = answered === null || typeof answered !== 'object' || typeof answered.then !== 'function';
          Promise.resolve(answered).then(done, () => failed('throw'));
        }
        function first(given) {
          first.called = true;
          return run(given);
        }
        first.called = false;
        function fail(kind) {
          hearing.isFailed = true;
          if (entry.failed === null) {
            skip();
            return;
          }
          const wasCalled = first.called;
          const again = function (given) {
            if (!wasCalled) return run(given);
            note('next', '', '', 1);
            if (given !== event) hearing.isSame = false;
            return result;
          };
          again.called = wasCalled;
          again.error = Object.freeze({ kind: kind, budget: 1000 });
          call(entry.failed, again, skip);
        }
        if (failure === 'throw' || failure === 'timeout') {
          fail(failure);
        } else if (failure === 'after') {
          try {
            entry.handler($, event, first);
          } catch (error) {
            hearing.isFailed = true;
          }
          note('return', '', '', 0);
          fail('timeout');
        } else {
          call(entry.handler, first, fail);
        }
        state.last = hearing;
        return hearing;
      }

      globalThis.Date = { now: () => state.now };
      return {
        $: $, on: on, state: state, modes: modes, values: values, fire: fire, give: give,
        registrations: registrations, catches: catches,
        heldCount: name => (held[name] || []).length,
        settle: function (name, index, value, isScripted) {
          const entry = held[name][index];
          entry.resolve(isScripted ? value : entry.value);
        },
        fail: (name, index) => held[name][index].reject(new Error('scripted')),
        count: () => acts.length,
        since: index => JSON.stringify(acts.slice(index)),
        last: function () {
          const hearing = state.last;
          return JSON.stringify({
            isAnswered: hearing.isAnswered, isBeneaths: hearing.isBeneaths === true, isSame: hearing.isSame, isFailed: hearing.isFailed,
            isSkipped: hearing.isSkipped, isDirect: hearing.isDirect, nextCount: hearing.nextCount, answer: json(hearing.value)
          });
        },
        // A piece for the reader and an event in the same moment: the piece
        // is there first, and nothing of it was taken yet. With `steps`, the
        // event comes that many steps later.
        giveAndFire: function (token, piece, steps, name, event) {
          give(token, piece);
          if (steps === 0) {
            fire(name, event, '');
            return;
          }
          let wait = Promise.resolve();
          for (let step = 1; step < steps; step += 1) wait = wait.then(() => {});
          wait.then(() => fire(name, event, ''));
        },
        unreadable: function (event, member) {
          Object.defineProperty(event, member, { get: function () { throw new Error('scripted'); }, enumerable: true });
          return event;
        },
        fromUnits: units => String.fromCharCode.apply(null, units)
      };
    })();
    """#

    // MARK: - One module

    let context: JSContext
    private let recorder: JSValue
    /// What went wrong outside the test's own expectations.
    private(set) var faults: [String] = []
    /// Every answer of the module's own.
    private var ownAnswers: [String] = []
    /// How many hearings were refused.
    var blockedCount: Int { ownAnswers.filter { $0 == Self.blockAnswer }.count }
    /// The helper the test speaks for: the last one opened.
    var token: String { "child-\(opened)" }

    static func source() throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(modulePath), encoding: .utf8)
    }

    /// Loads the committed file. `substitute` changes one named line of it.
    init(substitute: (find: String, put: String)? = nil) throws {
        var text: String = try Self.source()
        let exports: Int = text.components(separatedBy: "export").count - 1
        try #require(exports == 1, "the module has one export, not \(exports)")
        text = text.replacingOccurrences(of: "export ", with: "")
        if let substitute {
            try #require(text.components(separatedBy: substitute.find).count == 2, "the substituted line stands once")
            text = text.replacingOccurrences(of: substitute.find, with: substitute.put)
        }
        let context: JSContext = try #require(JSContext())
        context.evaluateScript(Self.recorder)
        let recorder: JSValue = try #require(context.evaluateScript("harness"))
        try #require(context.exception == nil, "the recorder: \(String(describing: context.exception))")
        self.context = context
        self.recorder = recorder
        context.evaluateScript(text)
        try #require(context.exception == nil, "the module does not load: \(String(describing: context.exception))")
        context.evaluateScript("register(harness.on)")
        try #require(context.exception == nil, "the module does not register: \(String(describing: context.exception))")
        setState("now", clock)
        setState("root", Self.pluginRoot)
        for name in ["process.send", "process.close", "prompt.submit", "turn.abort"] { mode(name, "hold") }
        restoreFacts()
    }

    /// Every fact as the plugin needs it to open its link.
    func restoreFacts() {
        for name in ["env.get", "fs.exists", "session.surfaces", "session.info", "session.id", "session.version"] { mode(name, "value") }
        value("env.get", Self.home)
        value("fs.exists", true)
        value("session.surfaces", ["terminal"])
        value("session.info", ["isHosted": false])
        value("session.id", Self.session)
        value("session.version", ["version": Self.lowestVersion])
    }

    private func check(_ what: String) {
        guard let exception = context.exception else { return }
        faults.append("\(what): \(exception)")
        context.exception = nil
    }

    private func invoke(_ method: String, _ arguments: [Any]) -> JSValue? {
        let result: JSValue? = recorder.invokeMethod(method, withArguments: arguments)
        check(method)
        return result
    }

    private func setState(_ name: String, _ value: Any) {
        recorder.objectForKeyedSubscript("state").setObject(value, forKeyedSubscript: name as NSString)
    }

    private func number(_ name: String) -> Int {
        Int(recorder.objectForKeyedSubscript("state").objectForKeyedSubscript(name).toInt32())
    }

    // MARK: The script

    /// The clock the module reads, in milliseconds.
    var clock: Double = 1_000_000 {
        didSet { setState("now", clock) }
    }
    var opened: Int { number("opened") }
    var rootReads: Int { number("rootReads") }
    var registrations: [String] { recorder.objectForKeyedSubscript("registrations").toArray() as? [String] ?? [] }
    var catches: [String] { recorder.objectForKeyedSubscript("catches").toArray() as? [String] ?? [] }

    func root(_ value: String?) {
        if let value { setState("root", value) } else { setState("rootMode", "missing") }
    }

    func rootFails() { setState("rootMode", "throw") }

    /// How one call answers: `value`, `hold`, `reject` or `throw`.
    func mode(_ name: String, _ mode: String) {
        recorder.objectForKeyedSubscript("modes").setObject(mode, forKeyedSubscript: name as NSString)
    }

    func value(_ name: String, _ value: Any) {
        recorder.objectForKeyedSubscript("values").setObject(value, forKeyedSubscript: name as NSString)
    }

    /// From here on every call on `$` fails in the same way.
    func breakEverything(_ mode: String) { setState("everything", mode) }

    /// `$.turn.abort` as another value, or no `$.turn` at all.
    func replaceAbort(_ script: String) {
        context.evaluateScript("harness.$.turn = " + script)
        check("replaceAbort")
    }

    /// The value `undefined`.
    var nothing: JSValue { JSValue(undefinedIn: context) }

    /// A text by its UTF-16 units, half a pair included.
    func text(units: [UInt16]) -> JSValue {
        invoke("fromUnits", [units.map { Int($0) }]) ?? nothing
    }

    /// A question about the module's own state.
    func holds(_ expression: String) -> Bool {
        let result: Bool = context.evaluateScript(expression)?.toBool() ?? false
        check(expression)
        return result
    }

    // MARK: What happened

    var count: Int { Int(invoke("count", [])?.toInt32() ?? 0) }

    func acts(since index: Int = 0) -> [Act] {
        guard let text: String = invoke("since", [index])?.toString(),
              let acts = try? JSONDecoder().decode([Act].self, from: Data(text.utf8)) else {
            faults.append("the record cannot be read")
            return []
        }
        return acts
    }

    /// The lines sent, all of them or since an index.
    func lines(since index: Int = 0) -> [String] {
        acts(since: index).filter { $0.name == "process.send" }.map(\.description)
    }

    func shown(since index: Int = 0) -> [String] {
        acts(since: index).filter { $0.name == "ui.log" }.map(\.detail)
    }

    func cancels(since index: Int = 0) -> [String] {
        acts(since: index).filter { $0.name == "turn.abort" }.map(\.detail)
    }

    func calls(_ name: String, since index: Int = 0) -> Int {
        acts(since: index).filter { $0.name == name }.count
    }

    // MARK: Events

    private func object(_ event: Event) -> JSValue {
        let value: JSValue = JSValue(object: event.members, in: context)
        guard let member = event.unreadable else { return value }
        return invoke("unreadable", [value, member]) ?? value
    }

    private struct Last: Decodable {
        let isAnswered: Bool, isBeneaths: Bool, isSame: Bool, isFailed: Bool, isSkipped: Bool, isDirect: Bool
        let nextCount: Int
        let answer: String
    }

    private func lastHearing(since index: Int) -> Hearing {
        let text: String = invoke("last", [])?.toString() ?? ""
        guard let last = try? JSONDecoder().decode(Last.self, from: Data(text.utf8)) else {
            faults.append("the hearing cannot be read")
            return Hearing(acts: [], isAnswered: false, isBeneaths: false, isSameEvent: false, isFailed: true, isSkipped: true,
                           isDirect: false, nextCount: 0, answer: "")
        }
        if last.isAnswered && !last.isBeneaths { ownAnswers.append(last.answer) }
        return Hearing(acts: acts(since: index), isAnswered: last.isAnswered, isBeneaths: last.isBeneaths, isSameEvent: last.isSame,
                       isFailed: last.isFailed, isSkipped: last.isSkipped, isDirect: last.isDirect, nextCount: last.nextCount,
                       answer: last.answer)
    }

    /// Lets the module hear one event, to the end of everything it starts.
    @discardableResult
    func hear(_ event: Event, failing failure: Failure? = nil) -> Hearing {
        let before: Int = count
        _ = invoke("fire", [event.name, object(event), failure?.rawValue ?? ""])
        return lastHearing(since: before)
    }

    /// The event comes in the middle of the next `$.prompt.submit`.
    func hearDuringSubmit(_ event: Event) {
        let scripted: JSValue = JSValue(newObjectIn: context)
        scripted.setObject(event.name, forKeyedSubscript: "name" as NSString)
        scripted.setObject(object(event), forKeyedSubscript: "event" as NSString)
        setState("during", scripted)
    }

    // MARK: The helper

    /// One piece of the helper's standard output.
    @discardableResult
    func give(_ text: String, to token: String? = nil) -> [Act] {
        give(piece: ["stream": "stdout", "text": text], to: token)
    }

    @discardableResult
    func give(piece: Any, to token: String? = nil) -> [Act] {
        let before: Int = count
        _ = invoke("give", [token ?? self.token, piece])
        return acts(since: before)
    }

    /// One line in one piece.
    @discardableResult
    func giveLine(_ line: String, to token: String? = nil) -> [Act] { give(line + "\n", to: token) }

    @discardableResult
    func giveExit(to token: String? = nil) -> [Act] {
        give(piece: ["exit": ["code": 0, "signal": NSNull()] as [String: Any]], to: token)
    }

    @discardableResult
    func rejectRead(to token: String? = nil) -> [Act] { give(piece: NSNull(), to: token) }

    /// A line is there and, before anything of it is taken, or `steps` steps
    /// later, an event is heard.
    @discardableResult
    func giveLine(_ line: String, steps: Int, then event: Event) -> Hearing {
        let before: Int = count
        _ = invoke("giveAndFire", [token, ["stream": "stdout", "text": line + "\n"], steps, event.name, object(event)])
        return lastHearing(since: before)
    }

    // MARK: Held calls

    func held(_ name: String) -> Int { Int(invoke("heldCount", [name])?.toInt32() ?? 0) }

    /// Answers one held call, the last one unless told otherwise.
    @discardableResult
    func settle(_ name: String, _ index: Int? = nil, with value: Any? = nil) -> [Act] {
        let before: Int = count
        _ = invoke("settle", [name, index ?? held(name) - 1, value ?? NSNull(), value != nil])
        return acts(since: before)
    }

    @discardableResult
    func fail(_ name: String, _ index: Int? = nil) -> [Act] {
        let before: Int = count
        _ = invoke("fail", [name, index ?? held(name) - 1])
        return acts(since: before)
    }

    /// The submission entered the session, with this text.
    @discardableResult
    func entered(_ text: String) -> [Act] {
        settle("prompt.submit", with: ["text": text, "origin": Event.own] as [String: Any])
    }

    /// The submission was dropped.
    @discardableResult
    func dropped() -> [Act] { settle("prompt.submit", with: ["drop": "not taken"]) }

    // MARK: - The closing check

    /// What holds in every test, checked when it ends: each line sent is one
    /// the wire's reader takes from the session's side; each line shown is
    /// one of the fixed ones and stands alone in its call; each answer of the
    /// module's own is one of the two fixed ones; the helper is started in
    /// one way; the submission has its two members; at most one line says
    /// that a reply was not confirmed; and nothing failed outside the test.
    func closingFaults() -> [String] {
        var found: [String] = faults
        var trips = 0
        for act in acts() {
            switch act.name {
            case "process.send":
                let line: String = act.description
                let bytes: [UInt8] = Array(line.utf8)
                if !act.detail.hasSuffix("\n") || line.contains("\n") { found.append("not one line: \(act.detail)") }
                if !bytes.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }) { found.append("not ASCII: \(line)") }
                guard case .frame(let frame) = ReplyFrames.read(bytes, form: .escaped, sentBy: .session) else {
                    found.append("the wire refuses: \(line.prefix(120))")
                    continue
                }
                if case .trip = frame { trips += 1 }
            case "ui.log":
                if act.count != 1 || !Fixed.logged.contains(act.detail) { found.append("shown: \(act.detail)") }
            case "process.open":
                if act.detail != "{\"argv\":[\"" + Self.helperPath + "\"]}" || act.token != "argv" || act.count != 1 {
                    found.append("opened with: \(act.detail)")
                }
            case "prompt.submit":
                if act.token != "asUser,text" || act.count != 1 || !act.detail.hasSuffix(",\"asUser\":true}") {
                    found.append("submitted with: \(act.token)")
                }
            case "turn.abort":
                if act.count != 1 { found.append("cancelled with: \(act.detail)") }
                if !act.isGuarded { found.append("a cancel's refusal is not handled: \(act.detail)") }
            case "env.get":
                if act.detail != "\"HOME\"" { found.append("environment: \(act.detail)") }
            case "fs.exists":
                if act.detail != "\"" + Self.home + "/" + Self.armedFile + "\"" { found.append("file: \(act.detail)") }
            case "session.surfaces", "session.info", "session.id", "session.version":
                if act.count != 0 { found.append("\(act.name) with an argument") }
            case "process.read", "process.close", "next", "return":
                continue
            default:
                found.append("not expected: \(act)")
            }
        }
        if trips > 1 { found.append("\(trips) trips") }
        for answer in ownAnswers where answer != Self.blockAnswer && answer != Self.inPlaceAnswer {
            found.append("answered: \(answer)")
        }
        return found
    }
}
