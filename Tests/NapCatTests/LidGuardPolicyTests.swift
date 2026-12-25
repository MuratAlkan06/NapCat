// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import NapCatWire
import Testing
@testable import NapCat

/// Pure Track B / B2 decision logic — the fire gate, the wall-clock cooldown,
/// ntfy topic/server validation, the app-generated message bodies, and the
/// send-outcome classifier. Table-driven like HysteresisEngineTests; nothing
/// here sends anything, opens a socket, or touches IOKit.
struct LidGuardPolicyTests {
    /// The destination every "valid config" row uses.
    static let sampleDestination = NtfyDestination(server: "https://ntfy.sh", topic: "napcat-test-topic")

    // MARK: - Fire gate

    /// One row of the gate table. The baseline is "everything is right, fire";
    /// each row flips exactly one condition unless noted.
    struct GateRow: Sendable {
        let id: String
        let enabled: Bool
        let topicValid: Bool
        let primed: Bool
        let stayAwakeObserved: Bool?
        let taskInFlight: Bool
        let sendInFlight: Bool
        let lastFiredAt: Double?
        let now: Double
        let expected: LidGuardGateDecision

        init(
            _ id: String,
            enabled: Bool = true,
            topicValid: Bool = true,
            primed: Bool = true,
            stayAwakeObserved: Bool? = false,
            taskInFlight: Bool = true,
            sendInFlight: Bool = false,
            lastFiredAt: Double? = nil,
            now: Double = 1_000_000,
            expected: LidGuardGateDecision
        ) {
            self.id = id
            self.enabled = enabled
            self.topicValid = topicValid
            self.primed = primed
            self.stayAwakeObserved = stayAwakeObserved
            self.taskInFlight = taskInFlight
            self.sendInFlight = sendInFlight
            self.lastFiredAt = lastFiredAt
            self.now = now
            self.expected = expected
        }

        var inputs: LidGuardGateInputs {
            LidGuardGateInputs(
                snapshot: LidGuardSnapshot(
                    enabled: enabled,
                    destination: topicValid ? LidGuardPolicyTests.sampleDestination : nil,
                    topicValid: topicValid,
                    primed: primed,
                    stayAwakeObserved: stayAwakeObserved,
                    taskInFlight: taskInFlight,
                    busySessionCount: taskInFlight ? 1 : 0
                ),
                sendInFlight: sendInFlight,
                lastFiredAt: lastFiredAt,
                now: now
            )
        }
    }

    static let gateRows: [GateRow] = [
        .init("G1 everything true", expected: .fire),
        .init("G2 feature off", enabled: false, expected: .skip(.disabled)),
        .init("G3 topic/server invalid", topicValid: false, expected: .skip(.invalidTopic)),
        .init("G4 never primed", primed: false, expected: .skip(.notPrimed)),
        .init("G5 stay-awake is ON — the Mac is not really sleeping on us",
              stayAwakeObserved: true, expected: .skip(.stayAwakeOn)),
        .init("G6 stay-awake UNREADABLE fires (fail toward notify)",
              stayAwakeObserved: nil, expected: .fire),
        .init("G7 no Claude task in flight", taskInFlight: false, expected: .skip(.noTaskInFlight)),
        .init("G8 cooldown still running", lastFiredAt: 1_000_000 - 60, expected: .skip(.cooldown)),
        .init("G9 cooldown expired exactly at the boundary",
              lastFiredAt: 1_000_000 - LidGuardTuning.cooldownSeconds, expected: .fire),
        .init("G10 cooldown one second short of the boundary",
              lastFiredAt: 1_000_000 - LidGuardTuning.cooldownSeconds + 1, expected: .skip(.cooldown)),
        .init("G11 cooldown expired across an overnight sleep (wall clock +8h)",
              lastFiredAt: 1_000_000 - 8 * 3_600, expected: .fire),
        .init("G12 a send is already in flight (single-flight)",
              sendInFlight: true, expected: .skip(.sendInFlight)),
        .init("G13 disabled beats every other reason",
              enabled: false, topicValid: false, primed: false,
              stayAwakeObserved: true, taskInFlight: false, sendInFlight: true,
              expected: .skip(.disabled)),
        .init("G14 clock jumped backwards — hold the cooldown, never double-notify",
              lastFiredAt: 1_000_000 + 3_600, expected: .skip(.cooldown)),
    ]

    @Test(arguments: gateRows)
    func fireGateTable(row: GateRow) {
        #expect(LidGuardPolicy.decide(row.inputs) == row.expected, "\(row.id)")
    }

    /// Guard against a row being silently dropped or duplicated.
    @Test func gateTableRowsAreUniqueAndComplete() {
        #expect(Self.gateRows.count == 14)
        #expect(Set(Self.gateRows.map(\.id)).count == Self.gateRows.count)
        // Every skip reason must be exercised by at least one row.
        let reasons: Set<LidGuardSkipReason> = Set(Self.gateRows.compactMap { row in
            if case .skip(let reason) = row.expected { return reason }
            return nil
        })
        let all: Set<LidGuardSkipReason> = [
            .disabled, .invalidTopic, .notPrimed, .stayAwakeOn,
            .noTaskInFlight, .cooldown, .sendInFlight,
        ]
        #expect(reasons == all)
    }

    /// A snapshot that CLAIMS a valid topic but carries no destination must
    /// never fire — the controller would have nothing to publish to.
    @Test func aMissingDestinationNeverFiresEvenIfTheFlagSaysValid() {
        let inputs = LidGuardGateInputs(
            snapshot: LidGuardSnapshot(
                enabled: true,
                destination: nil,
                topicValid: true,
                primed: true,
                stayAwakeObserved: false,
                taskInFlight: true,
                busySessionCount: 1
            ),
            sendInFlight: false,
            lastFiredAt: nil,
            now: 1_000_000
        )
        #expect(LidGuardPolicy.decide(inputs) == .skip(.invalidTopic))
    }

    // MARK: - Cooldown clock

    /// The cooldown MUST be measured on a clock that keeps ticking while the
    /// Mac is asleep. This encodes the difference: after an 8 h sleep a wall
    /// clock has advanced 8 h (cooldown expired), while an uptime/monotonic
    /// clock — `mach_absolute_time`, `SuspendingClock`, `DispatchTime` — has
    /// barely moved, so a cooldown built on one would never expire overnight.
    @Test func cooldownNeedsAClockThatAdvancesAcrossSleep() {
        let firedAt = 1_000_000.0
        let sleptEightHours = 8.0 * 3_600

        // Uptime-style: only the few awake seconds are counted.
        #expect(!LidGuardPolicy.cooldownExpired(lastFiredAt: firedAt, now: firedAt + 3))
        // Wall-clock over the same real interval.
        #expect(LidGuardPolicy.cooldownExpired(lastFiredAt: firedAt, now: firedAt + sleptEightHours))
    }

    @Test func neverFiredMeansCooldownIsExpired() {
        #expect(LidGuardPolicy.cooldownExpired(lastFiredAt: nil, now: 0))
    }

    @Test func cooldownIsAtLeastFifteenMinutes() {
        #expect(LidGuardTuning.cooldownSeconds >= 15 * 60)
    }

    /// The single tunable the design fixes by value — unchanged by the B4
    /// channel swap; the request timeout is deliberately far larger, because
    /// the sleep hold is a transmission window, not a deadline.
    @Test func ackHoldBudgetIsTheLockedValue() {
        #expect(LidGuardTuning.ackHoldBudget == 1.5)
        #expect(LidGuardTuning.forceAckCeiling < 30, "must never approach the OS ceiling")
        #expect(LidGuardTuning.ackHoldBudget < LidGuardTuning.forceAckCeiling)
        #expect(LidGuardTuning.requestTimeout > LidGuardTuning.ackHoldBudget)
    }

    // MARK: - Topic validation (ntfy grammar: ^[A-Za-z0-9_-]{1,64}$)

    @Test(arguments: [
        ("napcat-lid-8f3k2p", TopicValidation.valid("napcat-lid-8f3k2p")),
        ("  napcat_Lid_42  ", .valid("napcat_Lid_42")),
        ("A", .valid("A")),
        ("0", .valid("0")),
        (String(repeating: "a", count: 64), .valid(String(repeating: "a", count: 64))),
        ("", .empty),
        ("   ", .empty),
        ("\n", .empty),
        (String(repeating: "a", count: 65), .invalid),
        // A slash would add a second path segment — the whole reason for the
        // grammar.
        ("napcat/lid", .invalid),
        ("napcat.lid", .invalid),
        ("napcat?x=1", .invalid),
        ("napcat#frag", .invalid),
        ("nap cat", .invalid),
        ("napcat:8080", .invalid),
        ("napcat%2Flid", .invalid),
        ("nap\ncat", .invalid),
        ("nap\rcat", .invalid),
        ("nap\u{0000}cat", .invalid),
        ("nap\u{2028}cat", .invalid),
        ("nap\u{2029}cat", .invalid),
        ("napcät", .invalid),
        ("ナップキャット", .invalid),
        ("napcat🐱", .invalid),
    ])
    func topicValidationTable(raw: String, expected: TopicValidation) {
        #expect(LidGuardPolicy.validateTopic(raw) == expected)
    }

    /// F4: a stored topic is valid exactly as stored only when it is the
    /// value the alerts are sent to, unchanged; remote approvals read an
    /// item holding anything else as unreadable.
    @Test(arguments: [
        ("napcat-lid-8f3k2p", true),
        ("napcat_Lid_42", true),
        ("A", true),
        (String(repeating: "a", count: 64), true),
        ("", false),
        ("   ", false),
        ("\n", false),
        (" napcat-lid-8f3k2p", false),
        ("napcat-lid-8f3k2p ", false),
        ("napcat-lid-8f3k2p\n", false),
        ("\tnapcat-lid-8f3k2p\t", false),
        ("\u{00A0}napcat-lid-8f3k2p", false),
        (String(repeating: "a", count: 65), false),
        ("napcat/lid", false),
        ("nap cat", false),
        ("napcät", false),
    ])
    func aTopicIsValidAsStoredOnlyAsTheValueTheAlertsAreSentTo(stored: String, valid: Bool) {
        #expect(LidGuardPolicy.isNormalizedTopic(stored) == valid)
        #expect(valid == (LidGuardPolicy.normalizedTopic(stored) == stored), "the alerts' own rule, reused")
    }

    @Test func topicLengthCapMatchesTheNtfyGrammar() {
        #expect(LidGuardTuning.maxTopicLength == 64)
    }

    // MARK: - Server validation (https origin only)

    @Test(arguments: [
        ("https://ntfy.sh", ServerValidation.valid("https://ntfy.sh")),
        ("  https://ntfy.sh  ", .valid("https://ntfy.sh")),
        // Trailing-slash normalization: the sender always appends "/<topic>".
        ("https://ntfy.sh/", .valid("https://ntfy.sh")),
        ("https://ntfy.example.com:8443", .valid("https://ntfy.example.com:8443")),
        ("https://ntfy.example.com:8443/", .valid("https://ntfy.example.com:8443")),
        ("", .empty),
        ("   ", .empty),
        // http is refused outright: the topic (a password) rides in the URL.
        ("http://ntfy.sh", .invalid),
        ("HTTP://ntfy.sh", .invalid),
        ("ftp://ntfy.sh", .invalid),
        ("ntfy.sh", .invalid),
        ("//ntfy.sh", .invalid),
        ("https://", .invalid),
        // A server PATH would silently move the message to another topic.
        ("https://ntfy.sh/mytopic", .invalid),
        ("https://ntfy.sh/a/b", .invalid),
        ("https://ntfy.sh?x=1", .invalid),
        ("https://ntfy.sh#frag", .invalid),
        ("https://user:pw@ntfy.sh", .invalid),
        ("https://nt fy.sh", .invalid),
        ("https://ntfy.sh\nX", .invalid),
        // An INTERIOR line/paragraph separator survives the trim; reject it.
        // (A trailing one is trimmed like any newline and is therefore fine.)
        ("https://ntfy\u{2028}.sh", .invalid),
        ("https://ntfy\u{2029}.sh", .invalid),
        ("https://ntfy.sh\u{2028}", .valid("https://ntfy.sh")),

        // SECURITY REGRESSION ROWS (H1, security review 2026-09-09).
        // `URLComponents.host` is percent-DECODED while the path/query/fragment/
        // user guards see the UNdecoded parse, so every row below used to be
        // accepted and normalized into an origin that smuggled the decoded
        // character back in. Each is proven to reach a DIFFERENT address than
        // the user configured — the topic is a password, so that is a
        // credential-disclosure bug, not a cosmetic one.
        //
        // …the decoded "/" adds a host, leaving the real server in the path:
        // normalized to "https://evil.com/ntfy.sh".
        ("https://evil.com%2Fntfy.sh", .invalid),
        // …the decoded "#" puts the topic in a FRAGMENT (never sent at all).
        ("https://ntfy.sh%23x", .invalid),
        // …the decoded "?" puts the topic in a QUERY.
        ("https://ntfy.sh%3F", .invalid),
        // …path traversal out of the intended origin.
        ("https://ntfy.sh%2F..%2Fattacker.example", .invalid),
        // …DOUBLE-encoded "@": the `user == nil` guard sees no credentials,
        // but the produced URL resolves to host "evil.com".
        ("https://ntfy.sh%2540evil.com", .invalid),
        ("https://ntfy.sh%40evil.com", .invalid),
        ("https://ntfy.sh%2Fpath", .invalid),
        ("https://ntfy.sh%2f..%2fattacker.example", .invalid),
        ("https://ntfy.sh%00", .invalid),
        ("https://ntfy.sh%5Cevil", .invalid),
        ("https://%2Fntfy.sh", .invalid),
        // A bare "%" is not a host character either.
        ("https://ntfy%sh", .invalid),
        // Bracketed IPv6 literals: a DOCUMENTED non-goal (see
        // `LidGuardPolicy.isUsableServerHost`), rejected rather than parsed.
        ("https://[::1]", .invalid),
        ("https://[::1]:8443", .invalid),
        // IDN, BOTH spellings: `percentEncodedHost` escapes non-ASCII, and
        // Foundation decodes an `xn--…` label back to Unicode before we see it,
        // so neither form is usable. They never worked — `URL(string:)` rewrote
        // the Unicode host to punycode, which the sender's byte-identical check
        // refused while the config still read "valid". Now the rejection is
        // visible to the user. (Workaround: an ASCII host name or an IP.)
        ("https://ntfy.exämple.com", .invalid),
        ("https://ntfy.xn--exmple-cua.com", .invalid),
        // A port `URLComponents` cannot parse is reported as NO port at all, so
        // these used to normalize to a bare "https://ntfy.sh" and publish to
        // 443 — a truncation, which this validator does not do (I-2, review
        // closure pass 2026-09-09).
        ("https://ntfy.sh:99999999999999999999", .invalid),
        ("https://ntfy.sh:9223372036854775808", .invalid),
        // …but a bare trailing colon carries no port to begin with.
        ("https://ntfy.sh:", .valid("https://ntfy.sh")),
        // Ordinary hosts with the remaining allowlisted characters still pass.
        ("https://ntfy-2.internal_host.example.com:8443",
         .valid("https://ntfy-2.internal_host.example.com:8443")),
        ("https://192.168.1.10:8443", .valid("https://192.168.1.10:8443")),
    ])
    func serverValidationTable(raw: String, expected: ServerValidation) {
        #expect(LidGuardPolicy.validateServer(raw) == expected)
    }

    /// H1 root cause, stated as a property rather than a fixture list: whatever
    /// the input, an ACCEPTED origin never contains a character that could
    /// change the shape of `<server>/<topic>` — no `%` (hence no second decode
    /// pass), no `/ ? # @ [ ]`, no whitespace.
    @Test func anAcceptedOriginCanCarryNoUrlStructureAtAll() {
        let hostile = [
            "https://evil.com%2Fntfy.sh", "https://ntfy.sh%23x", "https://ntfy.sh%3F",
            "https://ntfy.sh%2F..%2Fattacker.example", "https://ntfy.sh%2540evil.com",
            "https://ntfy.sh%40evil.com", "https://ntfy.sh%2Fpath", "https://[::1]",
            "https://ntfy.sh/topic", "https://ntfy.sh?x=1", "https://ntfy.sh#f",
            "https://user:pw@ntfy.sh", "https://ntfy.exämple.com",
            "https://ntfy.xn--exmple-cua.com",
        ]
        for raw in hostile {
            #expect(LidGuardPolicy.validateServer(raw) == .invalid, "\(raw) must not be accepted")
        }
        // And the general property over every row the table accepts.
        for (raw, expected) in Self.acceptedServerFixtures {
            guard case .valid(let origin) = LidGuardPolicy.validateServer(raw) else {
                Issue.record("\(raw) should be accepted")
                continue
            }
            #expect(origin == expected)
            #expect(origin.hasPrefix("https://"))
            let authority = origin.dropFirst("https://".count)
            for forbidden in ["%", "/", "?", "#", "@", "[", "]", " ", "\\"] {
                #expect(!authority.contains(forbidden),
                        "'\(forbidden)' survived into the normalized origin '\(origin)'")
            }
        }
    }

    static let acceptedServerFixtures: [(String, String)] = [
        ("https://ntfy.sh", "https://ntfy.sh"),
        ("https://ntfy.sh/", "https://ntfy.sh"),
        ("https://ntfy.example.com:8443", "https://ntfy.example.com:8443"),
        ("https://192.168.1.10:8443", "https://192.168.1.10:8443"),
        ("https://ntfy-2.internal_host.example.com:8443", "https://ntfy-2.internal_host.example.com:8443"),
    ]

    /// The host allowlist itself (used by BOTH layers: the validator and the
    /// sender's postcondition).
    @Test func theHostAllowlistAcceptsOnlyPlainNames() {
        for host in ["ntfy.sh", "a", "0", "A-Z_az-09", "ntfy.example.com", "192.168.1.10", "xn--exmple-cua.com"] {
            #expect(LidGuardPolicy.isUsableServerHost(host), "'\(host)' is an ordinary host name")
        }
        for host in ["", "ntfy.sh/x", "ntfy.sh?x", "ntfy.sh#x", "ntfy.sh@x", "ntfy.sh%2F",
                     "[::1]", "ntfy.sh:8443", "ntfy sh", "ntfy.exämple.com", "ntfy.sh\\x"] {
            #expect(!LidGuardPolicy.isUsableServerHost(host), "'\(host)' must be refused")
        }
    }

    @Test func anOverlongServerIsRejectedNotTruncated() {
        let long = "https://" + String(repeating: "a", count: LidGuardTuning.maxServerLength) + ".example.com"
        #expect(LidGuardPolicy.validateServer(long) == .invalid)
    }

    /// An unset server is the public instance, not an error.
    @Test func anEmptyServerFallsBackToThePublicInstance() {
        #expect(LidGuardPolicy.normalizedServer("") == LidGuardTuning.defaultNtfyServer)
        #expect(LidGuardPolicy.normalizedServer("   ") == LidGuardTuning.defaultNtfyServer)
        #expect(LidGuardPolicy.normalizedServer("http://ntfy.sh") == nil)
        #expect(LidGuardTuning.defaultNtfyServer == "https://ntfy.sh")
    }

    // MARK: - Destination (the only constructor)

    @Test func aDestinationNeedsBothHalvesToValidate() {
        #expect(LidGuardPolicy.destination(server: "https://ntfy.sh", topic: "napcat-x")
                == NtfyDestination(server: "https://ntfy.sh", topic: "napcat-x"))
        // Empty server ⇒ default; the topic still decides.
        #expect(LidGuardPolicy.destination(server: "", topic: "napcat-x")
                == NtfyDestination(server: "https://ntfy.sh", topic: "napcat-x"))
        #expect(LidGuardPolicy.destination(server: "https://ntfy.sh", topic: "") == nil)
        #expect(LidGuardPolicy.destination(server: "https://ntfy.sh", topic: "bad/topic") == nil)
        #expect(LidGuardPolicy.destination(server: "http://ntfy.sh", topic: "napcat-x") == nil)
        // Normalization is applied on the way in.
        #expect(LidGuardPolicy.destination(server: "https://ntfy.sh/", topic: "  napcat-x ")
                == NtfyDestination(server: "https://ntfy.sh", topic: "napcat-x"))
    }

    @Test func anUnusableTopicLeavesTheFeatureInert() {
        #expect(LidGuardPolicy.normalizedTopic("bad/topic") == nil)
        #expect(LidGuardPolicy.armingState(
            enabled: true, server: "https://ntfy.sh", topic: "bad/topic", primedAt: 1) == .needsTopic)
        // …and so does an unusable SERVER, even with a perfect topic.
        #expect(LidGuardPolicy.armingState(
            enabled: true, server: "http://ntfy.sh", topic: "napcat-x", primedAt: 1) == .needsTopic)
    }

    // MARK: - Arming

    /// One arming row. A struct rather than a 5-tuple so the table stays
    /// readable (and so the parameterization has a single argument type).
    struct ArmingRow: Sendable {
        let id: String
        let enabled: Bool
        let server: String
        let topic: String
        let primedAt: Double
        let expected: LidGuardArmingState

        init(
            _ id: String,
            enabled: Bool = true,
            server: String = "https://ntfy.sh",
            topic: String = "napcat-x",
            primedAt: Double = 1,
            expected: LidGuardArmingState
        ) {
            self.id = id
            self.enabled = enabled
            self.server = server
            self.topic = topic
            self.primedAt = primedAt
            self.expected = expected
        }
    }

    static let armingRows: [ArmingRow] = [
        .init("A1 switched off", enabled: false, expected: .off),
        .init("A2 no topic", topic: "", expected: .needsTopic),
        .init("A3 blank topic", topic: "   ", expected: .needsTopic),
        .init("A4 topic outside the grammar", topic: "bad topic", expected: .needsTopic),
        .init("A5 unusable server blocks arming too", server: "notaserver", expected: .needsTopic),
        .init("A6 never primed", primedAt: 0, expected: .needsTestSend),
        .init("A7 fully configured", expected: .armed),
        .init("A8 empty server means the public instance", server: "", expected: .armed),
    ]

    @Test(arguments: armingRows)
    func armingStateTable(row: ArmingRow) {
        #expect(LidGuardPolicy.armingState(
            enabled: row.enabled,
            server: row.server,
            topic: row.topic,
            primedAt: row.primedAt
        ) == row.expected, "\(row.id)")
    }

    // MARK: - Message body (app-generated only)

    @Test func clockTimeIsFormattedFromTheGivenCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // 2023-11-14 22:13:20 UTC
        #expect(LidGuardPolicy.clockTime(Date(timeIntervalSince1970: 1_700_000_000), calendar: calendar) == "22:13")
        // Zero-padding both fields.
        #expect(LidGuardPolicy.clockTime(Date(timeIntervalSince1970: 3_660), calendar: calendar) == "01:01")
    }

    /// The body is a fixed template + the clock time + the COUNT. It must never
    /// contain anything that could have come from a session. The B4 channel
    /// swap deliberately left this wording untouched; the 2026-11-19 UI audit
    /// (N5) dropped only the "NapCat: " prefix — the push Title carries it.
    @Test(arguments: [0, 1, 2, 7])
    func lidAlertBodyIsTemplatePlusTimeAndCount(count: Int) {
        let body = LidGuardPolicy.messageBody(kind: .lidAlert(busySessionCount: count), clockTime: "22:49")
        #expect(body == "This Mac started going to sleep at 22:49 while "
                + LidGuardPolicy.taskPhrase(count)
                + " still running, and Stay Awake is off.")
        #expect(!body.contains("NapCat"), "the app name is the push Title, not the body (N5)")
        #expect(body.contains("22:49"))
        #expect(body.contains("Stay Awake is off"))
        if count > 1 {
            #expect(body.contains("\(count) Claude Code tasks"))
        } else if count == 1 {
            #expect(body.contains("1 Claude Code task"))
        } else {
            #expect(body.contains("a Claude Code task"))
        }
        // No placeholder ever leaks through.
        #expect(!body.contains("%"))
        #expect(!body.contains("nil"))
    }

    /// The test message primes BOTH features (lid alert and session alerts
    /// share the destination and the priming), so it names both. Literal (C6;
    /// N5 dropped the "NapCat " prefix — the push Title carries it).
    @Test func testMessageBodyIsSelfExplainingAndNamesTheChannel() {
        let body = LidGuardPolicy.messageBody(kind: .test, clockTime: "09:05")
        #expect(body == "Test message (09:05). ntfy push works — "
                + "this is how the lid-close and session alerts will reach you.")
        #expect(body.hasPrefix("Test message"))
        #expect(!body.contains("NapCat"), "the app name is the push Title, not the body (N5)")
        #expect(body.contains("09:05"))
        #expect(body.contains("ntfy"))
        #expect(body.contains("lid-close") && body.contains("session alerts"))
        #expect(!body.contains("Messages"), "no iMessage wording survives the channel swap")
    }

    /// C6 changed only the TEST body: the lid alert stays byte-identical
    /// (since N5, 2026-11-19, without the "NapCat: " prefix).
    @Test func lidAlertBodyIsByteIdentical() {
        #expect(LidGuardPolicy.messageBody(kind: .lidAlert(busySessionCount: 1), clockTime: "22:49")
                == "This Mac started going to sleep at 22:49 while 1 Claude Code task was still running, "
                + "and Stay Awake is off.")
        #expect(LidGuardPolicy.messageBody(kind: .lidAlert(busySessionCount: 3), clockTime: "07:05")
                == "This Mac started going to sleep at 07:05 while 3 Claude Code tasks were still running, "
                + "and Stay Awake is off.")
        #expect(LidGuardPolicy.messageBody(kind: .lidAlert(busySessionCount: 0), clockTime: "00:00")
                == "This Mac started going to sleep at 00:00 while a Claude Code task was still running, "
                + "and Stay Awake is off.")
    }

    /// Every leaf of a kind's associated values, walked through tuples,
    /// optionals and structs (`nil` carries nothing). A payload-free case has
    /// no leaves. F4 slice S2: the waiting buzz's prompt counts are a struct
    /// of Ints, so the walk descends into structs — a String hidden in one
    /// is caught like any other. AMENDED (#420, deliberate): a project label
    /// is one leaf, known by its type (was: a walk with no such type). It
    /// reflects with no children, so a struct that shows nothing else is a
    /// leaf too, and no leaf goes uncounted.
    static func payloadLeaves(_ kind: LidGuardMessageKind) -> [Any] {
        func leaves(_ value: Any) -> [Any] {
            if value is AlertProjectLabel { return [value] }
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .struct, mirror.children.isEmpty { return [value] }
            if mirror.displayStyle == .optional || mirror.displayStyle == .tuple || mirror.displayStyle == .struct {
                return mirror.children.flatMap { leaves($0.value) }
            }
            return [value]
        }
        return Mirror(reflecting: kind).children.flatMap { leaves($0.value) }
    }

    /// The set of message kinds is CLOSED — exactly five kinds since alert
    /// healing (issue #23) added the restore push — and carries no free text:
    /// every associated value in the whole enum is an Int (a count or
    /// minutes), walked down through tuples and optionals so a String hidden
    /// inside a multi-value payload cannot slip past. AMENDED (#420,
    /// deliberate): or, on the two session kinds alone and at most once, an
    /// `AlertProjectLabel` (was: Ints alone).
    @Test func messageKindsCarryNoFreeText() throws {
        let label = try AlertProjectLabelTests.label("garden")
        let kinds: [(kind: LidGuardMessageKind, leafCount: Int)] = [
            (.test, 0),
            (.lidAlert(busySessionCount: 3), 1),
            (.sessionFinished(minutes: 42, folded: 2, stillWorking: 1), 3),
            (.sessionFinished(minutes: nil, folded: 1, stillWorking: 0), 2),
            // F4 slice S2: + the five prompt counts (a struct of Ints);
            // hook v9: + the question count.
            (.needsAttention(minutes: 12, stillWorking: 1), 8),
            (.needsAttention(minutes: nil, stillWorking: 0), 7),
            (.needsAttention(minutes: 3, stillWorking: 0, prompts: WaitingPromptCounts(bash: 1, write: 2)), 8),
            (.needsAttention(minutes: 3, stillWorking: 0, questions: 1), 8),
            (.connectionRestored(minutes: 14, deliveredLate: 2, dropped: 0, lidMissed: 1), 4),
            (.sessionFinished(minutes: 42, folded: 2, stillWorking: 1, project: label), 4),
            (.needsAttention(minutes: 12, stillWorking: 1, project: label), 9),
        ]
        for (kind, leafCount) in kinds {
            let leaves = Self.payloadLeaves(kind)
            #expect(leaves.count == leafCount, "\(kind): the payload walk must see every value (non-vacuous)")
            for leaf in leaves {
                #expect(!(leaf is String), "a message kind must never carry a String payload")
                #expect(leaf is Int || leaf is AlertProjectLabel,
                        "\(kind): only Int counts / minutes and a project label may ride in a message kind")
            }
            #expect(leaves.filter { $0 is AlertProjectLabel }.count == (kind.project == nil ? 0 : 1), "\(kind): one label at most")
        }
        // EXHAUSTIVE on purpose — a sixth kind will not compile here until it
        // is consciously added to this closed-set lock (and to the walk above).
        for (kind, _) in kinds {
            switch kind {
            case .lidAlert, .test, .sessionFinished, .needsAttention, .connectionRestored: break
            }
        }
        // Counts / minutes are all that distinguish two messages of one kind.
        #expect(LidGuardMessageKind.lidAlert(busySessionCount: 3) != .lidAlert(busySessionCount: 4))
        #expect(LidGuardMessageKind.sessionFinished(minutes: 42, folded: 1, stillWorking: 0)
                != .sessionFinished(minutes: nil, folded: 1, stillWorking: 0))
        #expect(LidGuardMessageKind.needsAttention(minutes: 12, stillWorking: 0)
                != .needsAttention(minutes: 12, stillWorking: 1))
        #expect(LidGuardMessageKind.needsAttention(minutes: 12, stillWorking: 0)
                != .needsAttention(minutes: 12, stillWorking: 0, questions: 1))
        #expect(LidGuardMessageKind.needsAttention(minutes: 12, stillWorking: 0)
                != .needsAttention(minutes: 12, stillWorking: 0, project: label))
        #expect(LidGuardMessageKind.connectionRestored(minutes: 14, deliveredLate: 2, dropped: 0, lidMissed: 1)
                != .connectionRestored(minutes: 14, deliveredLate: 1, dropped: 1, lidMissed: 1))
    }

    // MARK: - Alert healing: the restore push (byte-locked, singular / plural)

    /// Literal expected strings — the base sentence, then one segment per
    /// non-zero count in a FIXED order (delivered late, dropped, lid missed),
    /// each with its singular and plural form. Never "0 min".
    static let connectionRestoredRows: [BodyRow] = [
        BodyRow(kind: .connectionRestored(minutes: 14, deliveredLate: 1, dropped: 0, lidMissed: 0),
                expected: "Connection was down 14 min. 1 session alert delivered late."),
        BodyRow(kind: .connectionRestored(minutes: 14, deliveredLate: 3, dropped: 0, lidMissed: 0),
                expected: "Connection was down 14 min. 3 session alerts delivered late."),
        BodyRow(kind: .connectionRestored(minutes: 750, deliveredLate: 0, dropped: 1, lidMissed: 0),
                expected: "Connection was down 750 min. 1 session alert dropped."),
        BodyRow(kind: .connectionRestored(minutes: 750, deliveredLate: 0, dropped: 4, lidMissed: 0),
                expected: "Connection was down 750 min. 4 session alerts dropped."),
        BodyRow(kind: .connectionRestored(minutes: 2, deliveredLate: 0, dropped: 0, lidMissed: 1),
                expected: "Connection was down 2 min. 1 lid alert missed."),
        BodyRow(kind: .connectionRestored(minutes: 2, deliveredLate: 0, dropped: 0, lidMissed: 2),
                expected: "Connection was down 2 min. 2 lid alerts missed."),
        BodyRow(kind: .connectionRestored(minutes: 1, deliveredLate: 1, dropped: 1, lidMissed: 1),
                expected: "Connection was down 1 min. 1 session alert delivered late. 1 session alert dropped. "
                    + "1 lid alert missed."),
        BodyRow(kind: .connectionRestored(minutes: 63, deliveredLate: 2, dropped: 5, lidMissed: 3),
                expected: "Connection was down 63 min. 2 session alerts delivered late. 5 session alerts dropped. "
                    + "3 lid alerts missed."),
        BodyRow(kind: .connectionRestored(minutes: 9, deliveredLate: 2, dropped: 0, lidMissed: 1),
                expected: "Connection was down 9 min. 2 session alerts delivered late. 1 lid alert missed."),
        // Never "0 min" (and never negative) — the policy rounds up to ≥ 1.
        BodyRow(kind: .connectionRestored(minutes: 0, deliveredLate: 1, dropped: 0, lidMissed: 0),
                expected: "Connection was down 1 min. 1 session alert delivered late."),
        BodyRow(kind: .connectionRestored(minutes: -4, deliveredLate: 0, dropped: 0, lidMissed: 1),
                expected: "Connection was down 1 min. 1 lid alert missed."),
        // Non-positive counts add no segment (the policy never sends a bare
        // base sentence; this only pins the degenerate shape).
        BodyRow(kind: .connectionRestored(minutes: 7, deliveredLate: 0, dropped: -1, lidMissed: 0),
                expected: "Connection was down 7 min."),
    ]

    @Test(arguments: connectionRestoredRows)
    func theRestorePushIsTheExactClosedVocabulary(row: BodyRow) {
        #expect(LidGuardPolicy.messageBody(kind: row.kind, clockTime: "22:49") == row.expected)
    }

    /// Property sweep: counts + minutes ONLY — no clock time, no placeholder,
    /// never "0 min" or a negative number, and the segments keep their order.
    @Test func restorePushBodiesHoldTheirInvariantsAcrossTheGrid() {
        for minutes in [-1, 0, 1, 59, 720] {
            for late in [-1, 0, 1, 2] {
                for dropped in [0, 1, 3] {
                    for lid in [0, 1, 2] {
                        let body = LidGuardPolicy.messageBody(
                            kind: .connectionRestored(minutes: minutes, deliveredLate: late, dropped: dropped,
                                                      lidMissed: lid), clockTime: "22:49")
                        #expect(body.hasPrefix("Connection was down \(max(1, minutes)) min."), "\(body)")
                        #expect(!body.contains("22:49") && !body.contains("nil") && !body.contains("Optional"))
                        #expect(!body.contains(" 0 ") && !body.contains("-"), "\(body)")
                        #expect(body.hasSuffix("."), "\(body)")
                        let order = ["delivered late", "dropped", "missed"].compactMap { body.range(of: $0)?.lowerBound }
                        #expect(order == order.sorted(), "segments out of order: \(body)")
                        #expect(body.contains("delivered late") == (late > 0))
                        #expect(body.contains("dropped") == (dropped > 0))
                        #expect(body.contains("missed") == (lid > 0))
                    }
                }
            }
        }
    }

    // MARK: - Track C bodies (closed vocabulary: counts + minutes only)

    struct BodyRow: Sendable, CustomTestStringConvertible {
        let kind: LidGuardMessageKind
        let expected: String
        var testDescription: String { expected }
    }

    /// Literal expected strings — deliberately NOT recomputed from the
    /// implementation's helpers, so a wording change has to be made here too.
    static let sessionFinishedRows: [BodyRow] = [
        // One session, minutes known.
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 1, stillWorking: 1),
                expected: "A Claude session finished after 42 min — 1 still working"),
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 1, stillWorking: 0),
                expected: "A Claude session finished after 42 min — none still working"),
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 1, stillWorking: 3),
                expected: "A Claude session finished after 42 min — 3 still working"),
        BodyRow(kind: .sessionFinished(minutes: 1, folded: 1, stillWorking: 0),
                expected: "A Claude session finished after 1 min — none still working"),
        // One session, minutes unknown / non-positive ⇒ omitted.
        BodyRow(kind: .sessionFinished(minutes: nil, folded: 1, stillWorking: 0),
                expected: "A Claude session finished — none still working"),
        BodyRow(kind: .sessionFinished(minutes: nil, folded: 1, stillWorking: 3),
                expected: "A Claude session finished — 3 still working"),
        BodyRow(kind: .sessionFinished(minutes: 0, folded: 1, stillWorking: 1),
                expected: "A Claude session finished — 1 still working"),
        BodyRow(kind: .sessionFinished(minutes: -5, folded: 1, stillWorking: 0),
                expected: "A Claude session finished — none still working"),
        // folded 0 (cannot happen) degrades to the single form.
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 0, stillWorking: 1),
                expected: "A Claude session finished after 42 min — 1 still working"),
        BodyRow(kind: .sessionFinished(minutes: nil, folded: 0, stillWorking: 0),
                expected: "A Claude session finished — none still working"),
        // Folded ⇒ the count leads, minutes are omitted even when known.
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 2, stillWorking: 0),
                expected: "2 Claude sessions finished — none still working"),
        BodyRow(kind: .sessionFinished(minutes: nil, folded: 2, stillWorking: 1),
                expected: "2 Claude sessions finished — 1 still working"),
        BodyRow(kind: .sessionFinished(minutes: 1, folded: 3, stillWorking: 0),
                expected: "3 Claude sessions finished — none still working"),
        BodyRow(kind: .sessionFinished(minutes: 0, folded: 5, stillWorking: 3),
                expected: "5 Claude sessions finished — 3 still working"),
        // A negative still-working count (cannot happen) reads as none.
        BodyRow(kind: .sessionFinished(minutes: 42, folded: 5, stillWorking: -2),
                expected: "5 Claude sessions finished — none still working"),
    ]

    static let needsAttentionRows: [BodyRow] = [
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 0),
                expected: "Claude is waiting for you — 12 min in"),
        BodyRow(kind: .needsAttention(minutes: 1, stillWorking: 0),
                expected: "Claude is waiting for you — 1 min in"),
        BodyRow(kind: .needsAttention(minutes: nil, stillWorking: 0),
                expected: "Claude is waiting for you"),
        BodyRow(kind: .needsAttention(minutes: 0, stillWorking: 0),
                expected: "Claude is waiting for you"),
        BodyRow(kind: .needsAttention(minutes: 42, stillWorking: 1),
                expected: "Claude is waiting for you — 42 min in — 1 other still working"),
        BodyRow(kind: .needsAttention(minutes: 42, stillWorking: 3),
                expected: "Claude is waiting for you — 42 min in — 3 others still working"),
        BodyRow(kind: .needsAttention(minutes: nil, stillWorking: 1),
                expected: "Claude is waiting for you — 1 other still working"),
        BodyRow(kind: .needsAttention(minutes: nil, stillWorking: 2),
                expected: "Claude is waiting for you — 2 others still working"),
        BodyRow(kind: .needsAttention(minutes: -3, stillWorking: -1),
                expected: "Claude is waiting for you"),
    ]

    /// Hook v9: a buzz that stands for one direct question. Only the opening
    /// changes; the parts after it are the waiting body's, byte for byte. A
    /// question count other than 1 is the plain waiting body.
    static let questionRows: [BodyRow] = [
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 0, questions: 1),
                expected: "Claude is asking you a question — 12 min in"),
        BodyRow(kind: .needsAttention(minutes: nil, stillWorking: 0, questions: 1),
                expected: "Claude is asking you a question"),
        BodyRow(kind: .needsAttention(minutes: 0, stillWorking: 0, questions: 1),
                expected: "Claude is asking you a question"),
        BodyRow(kind: .needsAttention(minutes: 42, stillWorking: 1, questions: 1),
                expected: "Claude is asking you a question — 42 min in — 1 other still working"),
        BodyRow(kind: .needsAttention(minutes: nil, stillWorking: 3, questions: 1),
                expected: "Claude is asking you a question — 3 others still working"),
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 1, prompts: WaitingPromptCounts(bash: 2), questions: 1),
                expected: "Claude is asking you a question — 12 min in — 2 Bash permission prompts — 1 other still working"),
        BodyRow(kind: .needsAttention(minutes: -3, stillWorking: -1, questions: 1),
                expected: "Claude is asking you a question"),
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 0, questions: 0),
                expected: "Claude is waiting for you — 12 min in"),
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 0, questions: 2),
                expected: "Claude is waiting for you — 12 min in"),
        BodyRow(kind: .needsAttention(minutes: 12, stillWorking: 0, questions: -1),
                expected: "Claude is waiting for you — 12 min in"),
    ]

    @Test(arguments: sessionFinishedRows + needsAttentionRows + questionRows)
    func trackCBodiesAreTheExactClosedVocabulary(row: BodyRow) {
        #expect(LidGuardPolicy.messageBody(kind: row.kind, clockTime: "22:49") == row.expected)
    }

    /// Hook v9 property sweep: with no question every waiting body is
    /// exactly the one it was (an explicit 0 is the default), and with one
    /// question it is that body with only the opening replaced.
    @Test func aQuestionChangesOnlyTheOpeningOfTheWaitingBody() {
        let generic = "Claude is waiting for you", question = "Claude is asking you a question"
        let prompts: [WaitingPromptCounts] = [.none, WaitingPromptCounts(bash: 1), WaitingPromptCounts(write: 1, edit: 2)]
        var checked = 0
        for minutes in [nil, -1, 0, 1, 42] as [Int?] {
            for stillWorking in [-1, 0, 1, 3] {
                for counts in prompts {
                    let before = LidGuardPolicy.messageBody(
                        kind: .needsAttention(minutes: minutes, stillWorking: stillWorking, prompts: counts), clockTime: "22:49")
                    let none = LidGuardPolicy.messageBody(
                        kind: .needsAttention(minutes: minutes, stillWorking: stillWorking, prompts: counts, questions: 0),
                        clockTime: "22:49")
                    let one = LidGuardPolicy.messageBody(
                        kind: .needsAttention(minutes: minutes, stillWorking: stillWorking, prompts: counts, questions: 1),
                        clockTime: "22:49")
                    #expect(none == before, "no question: byte-identical")
                    #expect(before.hasPrefix(generic))
                    #expect(one == question + before.dropFirst(generic.count), "\(one)")
                    checked += 1
                }
            }
        }
        #expect(checked == 60, "vacuity: the whole grid is walked")
    }

    /// Property sweep over the whole folded × stillWorking × minutes grid: no
    /// placeholder, no clock time (counts + minutes ONLY), never a "0 min" or a
    /// negative number, and the folded form never names minutes.
    @Test func trackCBodiesHoldTheirInvariantsAcrossTheGrid() {
        let minutesValues: [Int?] = [nil, -1, 0, 1, 42]
        for folded in [0, 1, 2, 5] {
            for stillWorking in [-1, 0, 1, 3] {
                for minutes in minutesValues {
                    let finished = LidGuardPolicy.messageBody(
                        kind: .sessionFinished(minutes: minutes, folded: folded, stillWorking: stillWorking),
                        clockTime: "22:49")
                    let waiting = LidGuardPolicy.messageBody(
                        kind: .needsAttention(minutes: minutes, stillWorking: stillWorking),
                        clockTime: "22:49")
                    for body in [finished, waiting] {
                        #expect(!body.contains("22:49"), "Track C bodies carry no clock time: \(body)")
                        #expect(!body.contains("nil") && !body.contains("%") && !body.contains("Optional"))
                        #expect(!body.contains(" 0 min") && !body.contains("-"), "\(body)")
                    }
                    #expect(finished.hasSuffix(LidGuardPolicy.stillWorkingPhrase(stillWorking)))
                    if folded >= 2 {
                        #expect(finished.hasPrefix("\(folded) Claude sessions finished — "))
                        #expect(!finished.contains("min"), "the folded form omits minutes: \(finished)")
                    } else {
                        #expect(finished.hasPrefix("A Claude session finished"))
                    }
                    #expect(waiting.hasPrefix("Claude is waiting for you"))
                }
            }
        }
    }

    @Test func stillWorkingPhraseTable() {
        #expect(LidGuardPolicy.stillWorkingPhrase(-1) == "none still working")
        #expect(LidGuardPolicy.stillWorkingPhrase(0) == "none still working")
        #expect(LidGuardPolicy.stillWorkingPhrase(1) == "1 still working")
        #expect(LidGuardPolicy.stillWorkingPhrase(2) == "2 still working")
        #expect(LidGuardPolicy.stillWorkingPhrase(3) == "3 still working")
    }

    // MARK: - Per-kind headers and send lanes

    struct KindTableRow: Sendable, CustomTestStringConvertible {
        let kind: LidGuardMessageKind
        let lane: NtfySendLane
        let priority: String
        let tags: String
        var testDescription: String { "\(kind)" }
    }

    /// THE per-kind table (literal values). The lid alert and the test send
    /// keep the B2 headers byte-for-byte and stay in the LID lane; both Track C
    /// kinds travel in the SESSION lane.
    static let kindTable: [KindTableRow] = [
        KindTableRow(kind: .lidAlert(busySessionCount: 2), lane: .lid, priority: "urgent", tags: "zzz,warning"),
        KindTableRow(kind: .test, lane: .lid, priority: "urgent", tags: "zzz,warning"),
        KindTableRow(kind: .sessionFinished(minutes: 42, folded: 1, stillWorking: 1), lane: .session,
                     priority: "high", tags: "white_check_mark"),
        KindTableRow(kind: .sessionFinished(minutes: nil, folded: 3, stillWorking: 0), lane: .session,
                     priority: "high", tags: "white_check_mark"),
        KindTableRow(kind: .needsAttention(minutes: 12, stillWorking: 0), lane: .session,
                     priority: "high", tags: "raised_hand"),
        KindTableRow(kind: .needsAttention(minutes: nil, stillWorking: 2), lane: .session,
                     priority: "high", tags: "raised_hand"),
        // Alert healing: the restore push mirrors the informational session
        // kinds (p4) and rides the SESSION lane.
        KindTableRow(kind: .connectionRestored(minutes: 14, deliveredLate: 2, dropped: 0, lidMissed: 0),
                     lane: .session, priority: "high", tags: "signal_strength"),
        KindTableRow(kind: .connectionRestored(minutes: 1, deliveredLate: 0, dropped: 0, lidMissed: 1),
                     lane: .session, priority: "high", tags: "signal_strength"),
    ]

    @Test(arguments: kindTable)
    func eachKindHasItsFixedHeadersAndLane(row: KindTableRow) {
        #expect(LidGuardPolicy.ntfyHeaders(for: row.kind) == NtfyHeaders(priority: row.priority, tags: row.tags))
        #expect(LidGuardPolicy.lane(for: row.kind) == row.lane)
    }

    /// Every lane is used by some kind (no dead lane), and the lid lane is
    /// NEVER shared with a session alert — the F2 starvation fix.
    @Test func theLidLaneIsNeverSharedWithASessionAlert() {
        for lane in NtfySendLane.allCases {
            #expect(Self.kindTable.contains { $0.lane == lane }, "\(lane) carries no kind")
        }
        #expect(LidGuardPolicy.lane(for: .sessionFinished(minutes: 1, folded: 1, stillWorking: 0)) != .lid)
        #expect(LidGuardPolicy.lane(for: .needsAttention(minutes: 1, stillWorking: 0)) != .lid)
        #expect(LidGuardPolicy.lane(for: .connectionRestored(minutes: 1, deliveredLate: 0, dropped: 0, lidMissed: 1))
                != .lid, "even a lid-misses-only restore push never takes the lid lane")
    }

    // MARK: - Send-outcome classifier (fixtures)

    @Test(arguments: [200, 201, 202, 204, 299])
    func twoHundredsAreAcceptedNotDelivered(status: Int) {
        #expect(LidGuardPolicy.classifySend(statusCode: status, transportErrorCode: nil) == .accepted)
    }

    @Test(arguments: [400, 401, 403, 404, 413, 429, 500, 502, 503])
    func nonSuccessStatusesAreRejectedWithTheirCode(status: Int) {
        #expect(LidGuardPolicy.classifySend(statusCode: status, transportErrorCode: nil) == .rejected(status))
    }

    /// A transport error whose meaning is "we never learned the answer" must
    /// not be reported as a failure — the POST may well have left the Mac
    /// before it went down.
    @Test(arguments: [
        URLError.timedOut.rawValue,
        URLError.cancelled.rawValue,
        URLError.networkConnectionLost.rawValue,
    ])
    func unknownOutcomeTransportErrorsAreUnconfirmed(code: Int) {
        #expect(LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: code) == .timedOutUnconfirmed)
        // Even with a status on the response, "we did not get an answer" wins.
        #expect(LidGuardPolicy.classifySend(statusCode: 200, transportErrorCode: code) == .timedOutUnconfirmed)
    }

    @Test func otherTransportErrorsAreNamedFromAFixedVocabulary() {
        #expect(LidGuardPolicy.classifySend(
            statusCode: nil, transportErrorCode: URLError.notConnectedToInternet.rawValue)
            == .sendFailed("this Mac had no internet connection"))
        #expect(LidGuardPolicy.classifySend(
            statusCode: nil, transportErrorCode: URLError.cannotFindHost.rawValue)
            == .sendFailed("the ntfy server name could not be resolved"))
        #expect(LidGuardPolicy.classifySend(
            statusCode: nil, transportErrorCode: URLError.secureConnectionFailed.rawValue)
            == .sendFailed("the secure connection to the ntfy server failed"))
        // M1 (C6): an arbitrary code is NOT on the pre-connect allow-list, so
        // its phase is unknown — unconfirmed, never a retryable failure. Was
        // `.sendFailed("the request failed (network error -424242)")`.
        #expect(LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: -424_242)
            == .timedOutUnconfirmed)
        // The name table's catch-all stays a fixed, number-only sentence.
        #expect(LidGuardPolicy.transportErrorName(-424_242) == "the request failed (network error -424242)")
    }

    /// M1 (C6): no transport error AND no HTTP response — nothing says whether
    /// the POST left, so it is unconfirmed (never retried), neither a success
    /// nor a retryable failure. Was `.sendFailed("the server sent no HTTP
    /// response")`.
    @Test func noResponseAndNoErrorIsUnconfirmedNotASuccess() {
        #expect(LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: nil) == .timedOutUnconfirmed)
    }

    /// M1 allow-list, literal: every code raised BEFORE the request body is
    /// sent, with the fixed-vocabulary sentence it must surface as.
    static let preConnectFixtures: [(Int, String)] = [
        (URLError.notConnectedToInternet.rawValue, "this Mac had no internet connection"),
        (URLError.internationalRoamingOff.rawValue, "this Mac had no internet connection"),
        (URLError.callIsActive.rawValue, "this Mac had no internet connection"),
        (URLError.dataNotAllowed.rawValue, "this Mac had no internet connection"),
        (URLError.cannotFindHost.rawValue, "the ntfy server name could not be resolved"),
        (URLError.dnsLookupFailed.rawValue, "the ntfy server name could not be resolved"),
        (URLError.cannotConnectToHost.rawValue, "the ntfy server refused the connection"),
        (URLError.secureConnectionFailed.rawValue, "the secure connection to the ntfy server failed"),
        (URLError.appTransportSecurityRequiresSecureConnection.rawValue,
         "the secure connection to the ntfy server failed"),
        (URLError.serverCertificateUntrusted.rawValue, "the ntfy server certificate was not trusted"),
        (URLError.serverCertificateHasBadDate.rawValue, "the ntfy server certificate was not trusted"),
        (URLError.serverCertificateNotYetValid.rawValue, "the ntfy server certificate was not trusted"),
        (URLError.serverCertificateHasUnknownRoot.rawValue, "the ntfy server certificate was not trusted"),
        (URLError.clientCertificateRejected.rawValue, "the ntfy server asked for a client certificate"),
        (URLError.clientCertificateRequired.rawValue, "the ntfy server asked for a client certificate"),
        (URLError.badURL.rawValue, "the ntfy server address is not usable"),
        (URLError.unsupportedURL.rawValue, "the ntfy server address is not usable"),
    ]

    /// Every pre-connect code is `sendFailed` with its OWN sentence (never the
    /// numeric catch-all) — and only these are, so only these are retried.
    @Test(arguments: preConnectFixtures)
    func preConnectTransportErrorsAreSendFailedWithTheirFixedName(code: Int, name: String) {
        #expect(LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: code) == .sendFailed(name))
        #expect(LidGuardPolicy.transportErrorName(code) == name)
        #expect(!name.contains("network error"), "\(code) must have a sentence of its own")
    }

    /// The allow-list is EXACTLY the reviewed set (adding a code is a conscious
    /// change here), and it never overlaps the unknown-outcome set.
    @Test func thePreConnectAllowListIsExactlyTheReviewedSet() {
        #expect(LidGuardPolicy.preConnectTransportErrorCodes == Set(Self.preConnectFixtures.map(\.0)))
        #expect(LidGuardPolicy.preConnectTransportErrorCodes.count == 17)
        #expect(Self.preConnectFixtures.count == 17, "no fixture duplicated")
        #expect(LidGuardPolicy.preConnectTransportErrorCodes
                    .isDisjoint(with: LidGuardPolicy.unconfirmedTransportErrorCodes))
    }

    /// M1: codes that can fire AFTER ntfy already has the message (the
    /// response could not be read or was malformed) and codes of unknown phase
    /// are all unconfirmed — so the finish-alert retry can never duplicate a
    /// push that landed. Literal values, as the security review named them.
    @Test(arguments: [
        -1011,    // badServerResponse
        -1014,    // zeroByteResource
        -1015,    // cannotDecodeRawData
        -1016,    // cannotDecodeContentData
        -1017,    // cannotParseResponse
        -1103,    // dataLengthExceedsMaximum
        -1021,    // requestBodyStreamExhausted
        -1,       // URLError.unknown — also what a foreign error domain maps to
        -9999,    // a code nobody listed
    ])
    func postConnectAndUnknownTransportErrorsAreUnconfirmed(code: Int) {
        #expect(LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: code) == .timedOutUnconfirmed)
        #expect(LidGuardPolicy.classifySend(statusCode: 200, transportErrorCode: code) == .timedOutUnconfirmed)
        #expect(!LidGuardPolicy.preConnectTransportErrorCodes.contains(code))
    }

    /// The literals above really are the URLError codes the review named.
    @Test func theReviewedPostConnectCodesHaveTheirDocumentedValues() {
        #expect(URLError.badServerResponse.rawValue == -1011)
        #expect(URLError.zeroByteResource.rawValue == -1014)
        #expect(URLError.cannotDecodeRawData.rawValue == -1015)
        #expect(URLError.cannotDecodeContentData.rawValue == -1016)
        #expect(URLError.cannotParseResponse.rawValue == -1017)
        #expect(URLError.dataLengthExceedsMaximum.rawValue == -1103)
        #expect(URLError.requestBodyStreamExhausted.rawValue == -1021)
        #expect(URLError.unknown.rawValue == -1)
    }

    /// SECURITY: the failure detail must be drawn from a fixed vocabulary, not
    /// from `error.localizedDescription`, because that string can carry the
    /// failing URL — and the URL contains the topic, which is the password.
    @Test func noClassifiedFailureDetailCanEverCarryAUrlOrTopic() {
        let codes = [-1, 0, -999, -1001, -1003, -1004, -1005, -1009, -1200, -1202, -424_242]
            + LidGuardPolicy.preConnectTransportErrorCodes.sorted()
        var failures = 0
        for code in codes {
            let outcome = LidGuardPolicy.classifySend(statusCode: nil, transportErrorCode: code)
            guard case .sendFailed(let detail) = outcome else { continue }
            failures += 1
            for forbidden in ["http", "://", "ntfy.sh/", "/napcat"] {
                #expect(!detail.lowercased().contains(forbidden),
                        "the detail for \(code) must never look like a URL: \(detail)")
            }
        }
        #expect(failures >= LidGuardPolicy.preConnectTransportErrorCodes.count, "vacuity guard")
        for code in codes {
            let name = LidGuardPolicy.transportErrorName(code)
            #expect(!name.contains("://"))
        }
    }

    // MARK: - Outcome log split (the topic must never reach a .public line)

    /// The free-form `sendFailed` detail is the only variable text a log line
    /// carries. The split locks it into the PRIVATE field while the public
    /// category stays free of it, so the logging path can route it through
    /// `privacy: .private`. HTTP status codes are not secrets and therefore may
    /// ride in the public category.
    @Test func outcomeLogSplitKeepsTheFreeFormDetailOutOfThePublicCategory() {
        for outcome in [MessageSendOutcome.accepted, .timedOutUnconfirmed, .rejected(403)] {
            let fields = LidGuardPolicy.outcomeLogFields(outcome)
            #expect(fields.privateDetail == nil, "\(outcome) carries no free-form detail")
            #expect(!fields.publicCategory.isEmpty)
        }
        #expect(LidGuardPolicy.outcomeLogFields(.rejected(403)).publicCategory == "rejected(HTTP 403)")
        let fields = LidGuardPolicy.outcomeLogFields(.sendFailed("the ntfy server refused the connection"))
        #expect(fields.publicCategory == "sendFailed")
        #expect(fields.privateDetail == "the ntfy server refused the connection")
        #expect(!fields.publicCategory.contains("ntfy server"))
    }

    // MARK: - Wiring predicate

    @Test func debugSimulatorModeMayNotConstructTheSubsystem() {
        #expect(!LidGuardPolicy.lidGuardMayBeConstructed(debugBattery: true))
        #expect(LidGuardPolicy.lidGuardMayBeConstructed(debugBattery: false))
    }

    // MARK: - B1 reuse: fresh marker count

    @Test func freshMarkerCountCountsOnlyFreshMarkers() {
        let now = 1_000_000
        let markers = [
            BusyMarker(ts: now - 10, event: "UserPromptSubmit", pid: 1, src: "cli"),
            BusyMarker(ts: now - 60, event: "UserPromptSubmit", pid: 2, src: "cli"),
            // stale (>12h) and future-dated markers never count
            BusyMarker(ts: now - ClaudeBusyConstants.freshnessCapSeconds - 1, event: "UserPromptSubmit", pid: 3, src: "cli"),
            BusyMarker(ts: now + 60, event: "UserPromptSubmit", pid: 4, src: "cli"),
        ]
        #expect(ClaudeActivityPolicy.freshMarkerCount(markers: markers, now: now) == 2)
        #expect(ClaudeActivityPolicy.freshMarkerCount(markers: [], now: now) == 0)
    }
}
