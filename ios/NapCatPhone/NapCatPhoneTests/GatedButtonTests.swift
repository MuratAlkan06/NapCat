import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The gate in front of a prompt's answers, a reply's Send (#422) and the
/// pairing's Codes Match (#442), on a screen that is up: what starts the time anew there, a touch and a
/// VoiceOver activation alike, and that nothing goes around it. The clock is
/// the test's.
@MainActor @Suite(.serialized) struct GatedButtonTests {
    struct Shown {
        var top: CGFloat = 100
        var words = "Go"
        var isOn = true
        var target: [UInt8] = [1]
        var bytes: [UInt8] = [2]
        var isActive = true
    }

    /// One gated button on a screen, and how often it handed its action on.
    @MainActor final class Stage {
        let uptime = TestUptime()
        let model = OutcomeFeelTests.Model(Shown())
        private(set) var taken = 0
        private var live: LiveView?

        var window: UIWindow { get throws { try #require(live?.window) } }
        var button: NSObject { get throws { try #require(Accessible.buttons(try window, "Go").first) } }

        func open() async throws {
            live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
                VStack(spacing: 0) {
                    Color.clear.frame(height: shown.top)
                    GatedButton(target: shown.target, bytes: shown.bytes, terms: self.uptime.terms(isActive: shown.isActive),
                                action: { self.taken += 1 }) { Text(verbatim: shown.words) }
                        .buttonStyle(RequestButtonStyle(emphasis: .accent))
                        .disabled(!shown.isOn)
                    Spacer(minLength: 0)
                }
            }, size: CGSize(width: 375, height: 667))
            let isUp: Bool = try await Accessible.wait(try #require(live)) { try !Accessible.buttons(self.window, "Go").isEmpty }
            try #require(isUp)
            try await Accessible.settle(try #require(live))
        }

        func settle() async throws { try await live?.run(for: .milliseconds(120)) }

        func show(_ change: (inout Shown) -> Void) async throws {
            change(&model.value)
            try await settle()
        }

        func close() { live?.close() }

        /// Whether an activation of VoiceOver's at this moment is taken.
        func activates() throws -> Bool {
            let before: Int = taken
            _ = try button.accessibilityActivate()
            return taken == before + 1
        }

        /// Whether a touch that began at `moment`, at `point` or in the
        /// button's middle, and leaves after `during` is.
        func takes(touchBegan moment: TimeInterval, at point: CGPoint? = nil, during: () -> Void = {}) throws -> Bool {
            let before: Int = taken
            try Accessible.touch(try button, in: try window, began: moment, at: point, during: during)
            return taken == before + 1
        }

        /// Passes the time since now, less an instant and then in full, and
        /// says what is taken at each.
        func passes() throws -> [Bool] {
            uptime.advance(TouchShield.time - TouchShieldTests.instant)
            let early: Bool = try activates()
            uptime.advance(TouchShieldTests.instant)
            return [early, try activates()]
        }
    }

    static func stage(_ work: (Stage) async throws -> Void) async throws {
        try await Accessible.on {
            let stage = Stage()
            try await stage.open()
            defer { stage.close() }
            try await work(stage)
        }
    }

    enum Change: CaseIterable { case moves, goesOffAndOn, becomesAnothers, holdsOtherBytes, comesBackActive }

    /// Each starts the time anew, however long the button had stood.
    @Test(arguments: Change.allCases) func aChangeStartsTheTimeAnew(_ change: Change) async throws {
        try await Self.stage { stage in
            #expect(try stage.passes() == [false, true], "as it comes onto the screen")
            stage.uptime.advance(100)
            #expect(try stage.activates(), "it stands")
            switch change {
            case .moves:
                try await stage.show { $0.top = 104 }
            case .goesOffAndOn:
                try await stage.show { $0.isOn = false }
                stage.uptime.advance(100)
                #expect(try !stage.activates(), "off offer")
                try await stage.show { $0.isOn = true }
            case .becomesAnothers:
                try await stage.show { $0.target = [7] }
            case .holdsOtherBytes:
                try await stage.show { $0.bytes = [7] }
            case .comesBackActive:
                try await stage.show { $0.isActive = false }
                stage.uptime.advance(100)
                #expect(try !stage.activates(), "the app is not active")
                try await stage.show { $0.isActive = true }
            }
            #expect(try !stage.activates(), "at once")
            #expect(try stage.passes() == [false, true])
        }
    }

    /// A redraw that changes none of these starts nothing.
    @Test func aRedrawStartsNothing() async throws {
        try await Self.stage { stage in
            #expect(try stage.passes() == [false, true])
            try await stage.show { $0.words = "Go on" }
            #expect(try stage.activates())
        }
    }

    /// A touch counts from its beginning, however late it ends; the next
    /// VoiceOver activation is none of its.
    @Test func aTouchCountsFromItsBeginning() async throws {
        try await Self.stage { stage in
            let full: TimeInterval = stage.uptime.now + TouchShield.time
            let early: Bool = try stage.takes(touchBegan: full - TouchShieldTests.instant) { stage.uptime.advance(10) }
            #expect(!early, "it began too early, and ended long after")
            let next: Bool = try stage.takes(touchBegan: full)
            #expect(next, "it began as the time was full")
            stage.uptime.advance(TouchShield.time)
            #expect(try stage.activates(), "VoiceOver's own, after a touch")
        }
    }

    /// A touch counts only if it began on the button itself, however long that
    /// had stood; VoiceOver's activation has no place, and is taken as before.
    @Test func aTouchCountsOnTheButtonAlone() async throws {
        try await Self.stage { stage in
            let frame: CGRect = try #require(Accessible.frames(try stage.window)["Go"])
            stage.uptime.advance(1_000)
            for (inside, outside) in zip(frame.atEdges(1), frame.atEdges(-1)) {
                let takesBeside: Bool = try stage.takes(touchBegan: stage.uptime.now, at: outside)
                #expect(!takesBeside, "\(outside), beside \(frame)")
                let takesOn: Bool = try stage.takes(touchBegan: stage.uptime.now, at: inside)
                #expect(takesOn, "\(inside), on \(frame)")
            }
            let far: Bool = try stage.takes(touchBegan: stage.uptime.now, at: CGPoint(x: frame.midX, y: frame.maxY + 400))
            #expect(!far)
            stage.uptime.advance(TouchShield.time)
            #expect(try stage.activates(), "VoiceOver's own")
        }
    }

    /// A sheet that slides in stands nowhere until it is there, and its
    /// controls' time starts then, however it was laid out before.
    @Test func aSheetSlidingInIsAMove() async throws {
        try await Accessible.on {
            let uptime = TestUptime()
            let live = try LiveView(Color.white, size: CGSize(width: 375, height: 667))
            defer { live.close() }
            var taken = 0
            let sheet = UIHostingController(rootView: GatedButton(target: [1], bytes: [2], terms: uptime.terms(), action: { taken += 1 }) {
                Text(verbatim: "Go")
            }.buttonStyle(RequestButtonStyle(emphasis: .accent)))
            let root = try #require(live.window.rootViewController)
            live.window.layer.speed = 0.2
            root.present(sheet, animated: true)
            @MainActor func activate() throws -> Int {
                _ = try #require(Accessible.buttons(live.window, "Go").first).accessibilityActivate()
                return taken
            }
            let isLaidOut: Bool = try await Accessible.wait(live) { !Accessible.buttons(live.window, "Go").isEmpty }
            uptime.advance(100)
            #expect(try activate() == 0, "on its way, though it was laid out long ago")
            try #require(isLaidOut && sheet.isBeingPresented, "vacuity: it was on its way")
            // The time starts as it arrives, not as it was last seen on its way.
            uptime.advance(100)
            let isThere: Bool = try await Accessible.wait(live) { !sheet.isBeingPresented }
            try #require(isThere)
            try await live.run()
            #expect(try activate() == 0, "just there")
            uptime.advance(TouchShield.time - TouchShieldTests.instant)
            #expect(try activate() == 0)
            uptime.advance(TouchShieldTests.instant)
            #expect(try activate() == 1)
        }
    }

    /// A control drawn on its way to where it is laid out is moving, also
    /// where nothing but the picture says so.
    @Test func aControlSeenOnItsWayIsMoving() async throws {
        try await Self.stage { stage in
            stage.uptime.advance(100)
            #expect(try stage.activates())
            let view = try #require(try stage.window.rootViewController?.view)
            var isThere = false
            UIView.animate(withDuration: 2, animations: { view.transform = CGAffineTransform(translationX: 0, y: 150) }, completion: { _ in isThere = true })
            try await stage.settle()
            stage.uptime.advance(100)
            #expect(try !stage.activates(), "on its way")
            try #require(!isThere, "vacuity: it was on its way")
            for _ in 0..<80 where !isThere { try await stage.settle() }
            #expect(try stage.passes() == [false, true], "there, since it was last seen on its way")
        }
    }

    // MARK: One gate

    typealias Source = CloudKitStructureTests.Source
    static let gateFile = "\(CloudKitStructureTests.appDir)/Screen/GatedButton.swift"
    static let sheetFile = PendingRequestScreenTests.sheetFile
    static let screenFile = PendingRequestScreenTests.screenFile
    static let replyFile = "\(CloudKitStructureTests.appDir)/Screen/ReplyScreen.swift"
    static let pairingFile = PairingScreenTests.screenFile
    static let fieldFile = ReplyStructureTests.fieldFile

    /// The gate's button, whole: its one action asks the gate first.
    static let gateBody = "let use = TouchShield.Use(target: target, bytes: bytes, isOffered: isEnabled, isActive: isActive) "
        + "Button(action: { if gate.takes(use) { action() } }) { words } "
        + ".onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { gate.laidOut(at: $0) } "
        + ".onChange(of: use, initial: true) { _, use in gate.stands(for: use) } "
        + ".background { PlaceReader(gate: gate) } .gesture(TouchReader(gate: gate))"
    static let takesBody = "stands(for: use) look() return shield.takes(touch.ofActivation(at: clock.now()))"
    /// When and where a touch began, read as it comes.
    static let touchBody = "look() let isOnControl: Bool = spot.map { $0.bounds.contains(finger.location(in: $0)) } ?? false "
        + "touch.touchBegan(at: finger.timestamp, isOnControl: isOnControl)"
    /// A control whose sheet leaves or is pulled stands nowhere.
    static let leavesBody = "super.viewWillDisappear(animated) gate.comesToRest(false)"
    /// One that is not on a window counts as moving, and one that is drawn
    /// elsewhere than it is laid out.
    static let movingBody = "guard let spot, let window = spot.window else { return true } let drawn = spot.layer.presentation() ?? spot.layer "
        + "let shown = drawn.convert(drawn.bounds, to: window.layer.presentation() ?? window.layer) "
        + "let laidOut = spot.convert(spot.bounds, to: window) "
        + "return abs(shown.midX - laidOut.midX) > 0.5 || abs(shown.midY - laidOut.midY) > 0.5"
    /// Codes Match's gate: for this pairing's fingerprint, and the code as shown.
    static let codesMatchGate = "GatedButton(target: Array(fingerprint.digits.utf8), bytes: Array(fingerprint.grouped.utf8), terms: terms, action: confirm)"
    /// Where a gate stands: the two answers and the replies' one Send.
    /// AMENDED (#442, deliberate): and the pairing's Codes Match (was: those
    /// three).
    static let gates: [String: [String: Int]] = [
        "Screen/GatedButton.swift": ["struct GatedButton<Words: View>: View {": 1],
        "Screen/PendingRequestScreen.swift": [
            "GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: allow) {": 1,
            "GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: deny) {": 1],
        "Screen/ReplyScreen.swift": ["GatedButton(target: card.slot, bytes: composer.bytes, terms: terms, action: { send(card.slot) }) {": 1],
        "Screen/PairingScreen.swift": [codesMatchGate + " {": 1],
    ]
    /// The inbox's answers and the board's send are called where the sheets
    /// hand them to their screens, and nowhere else in the app.
    static let answers: [String: [String: Int]] = [
        "Screen/PendingRequestSheet.swift": ["allow: { Task { await inbox.allow(id) } },": 1, "deny: { Task { await inbox.deny(id) } })": 1]]
    static let sends: [String: [String: Int]] = ["Screen/ReplyScreen.swift": ["send: { slot in Task { await board.send(slot) } })": 2]]
    /// The pairing's confirm (#442): declared by the ceremony, and called where
    /// the pairing sheet hands it to its screen.
    static let confirmCalls: [String: [String: Int]] = [
        "Model/PairingCeremony.swift": ["func confirmCodesMatch() {": 1],
        "Screen/PairingScreen.swift": ["confirm: { ceremony.confirmCodesMatch() },": 1]]
    /// Every line of the pairing's screen that names what it was handed: its
    /// declaration, the gate's, the sheet's argument and the preview's.
    static let confirms: [String: [String: Int]] = ["Screen/PairingScreen.swift": [
        "let confirm: () -> Void": 1, codesMatchGate + " {": 1, "confirm: { ceremony.confirmCodesMatch() },": 1,
        "confirm: {}, cancel: {}, again: {})": 1]]
    /// What a control takes a touch on: the touches' clock, and the scene as
    /// each sheet reads it.
    /// AMENDED (#442, deliberate): and the pairing's, for Codes Match (was: the
    /// prompt's and the replies').
    static let terms: [String: [String: Int]] = [
        "Model/TouchShield.swift": ["struct TouchTerms: Sendable {": 1],
        "Screen/GatedButton.swift": ["init(target: [UInt8], bytes: [UInt8], terms: TouchTerms, action: @escaping () -> Void, @ViewBuilder words: () -> Words) {": 1],
        "Screen/PendingRequestScreen.swift": ["let terms: TouchTerms": 1, "private let previewTerms = TouchTerms(clock: .system, isActive: true)": 1],
        "Screen/PendingRequestSheet.swift": ["terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),": 1],
        "Screen/ReplyScreen.swift": ["let terms: TouchTerms": 2, "waiting: 0, terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),": 1,
                                     "waiting: waiting, terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),": 1],
        "Screen/PairingScreen.swift": ["let terms: TouchTerms": 1, "terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),": 1,
                                       "scanFailed: {}, askCamera: {}, now: .now, terms: TouchTerms(clock: .system, isActive: true),": 1],
    ]
    /// Every line of the two screens that names an answer or `send`.
    static let handedOn: [String: [String: Int]] = [
        "Screen/PendingRequestScreen.swift": ["GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: allow) {": 1,
                                              "GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: deny) {": 1],
        "Screen/ReplyScreen.swift": ["let send: ([UInt8]) -> Void": 2,
                                     "ReplyCardView(card: card, now: now, biometry: biometry, terms: terms, edit: edit, send: send)": 2,
                                     "GatedButton(target: card.slot, bytes: composer.bytes, terms: terms, action: { send(card.slot) }) {": 1,
                                     "send: { slot in Task { await board.send(slot) } })": 4],
    ]

    static func gateFailures(_ app: [Source]) -> [String] {
        var failures: [String] = ReplyStructureTests.pinned("var body: some View {", gateBody, in: gateFile, app, what: "the gate's button")
        failures += ReplyStructureTests.pinned("func takes(_ use: TouchShield.Use) -> Bool {", takesBody, in: gateFile, app, what: "the gate's answer")
        failures += ReplyStructureTests.pinned("func touchBegan(_ finger: UITouch) {", touchBody, in: gateFile, app, what: "the gate's reading of a touch")
        failures += ReplyStructureTests.pinned("override func viewWillDisappear(_ animated: Bool) {", leavesBody, in: gateFile, app, what: "the gate as its sheet leaves")
        failures += ReplyStructureTests.pinned("private var isMoving: Bool {", movingBody, in: gateFile, app, what: "the gate's reading of a move")
        failures += ReplyStructureTests.sites(#"\bGatedButton\b"#, gates, app, rule: "the gate stands before the four controls")
        failures += ReplyStructureTests.sites(#"\binbox\s*\??\.\s*(?:allow|deny)\b"#, answers, app, rule: "a prompt is answered from its sheet alone")
        failures += ReplyStructureTests.sites(#"\bboard\s*\??\.\s*send\b"#, sends, app, rule: "a reply is sent from its screens alone")
        failures += ReplyStructureTests.sites(#"\bconfirmCodesMatch\b"#, confirmCalls, app, rule: "a pairing is confirmed from its sheet alone")
        failures += ReplyStructureTests.sites(#"\bconfirm\b"#, confirms, app.filter { $0.path == pairingFile },
                                              rule: "the pairing's screen hands the confirm on through the gate alone")
        failures += ReplyStructureTests.sites(#"\bTouchTerms\b"#, terms, app, rule: "a control is told of the scene by its sheet")
        let screens: [Source] = app.filter { [screenFile, replyFile].contains($0.path) }
        failures += ReplyStructureTests.sites(#"(?<![.\w])(?:allow|deny|send)\b(?!:)|\bboard\.send\b|\bsend:"#, handedOn, screens,
                                              rule: "a screen hands an answer on through the gate alone")
        // AMENDED (#415, deliberate): the file of the keyboard's row, a fifth
        // (was: four).
        // AMENDED (#442, deliberate): the pairing's, a sixth (was: five).
        let code: [Source] = ReplyStructureTests.code(app)
            .filter { [screenFile, sheetFile, replyFile, gateFile, fieldFile, pairingFile].contains($0.path) }
        if code.count != 6 { failures.append("a file with a button is not read (the search would be vacuous)") }
        for (path, text) in code {
            for pattern in [#"\baccessibilityAction\w*"#, #"\bkeyboardShortcut\b"#, #"\bonTapGesture\b"#, #"\bonSubmit\b"#, #"\bonLongPress\w*"#,
                            #"\bsimultaneousGesture\b"#, #"\bhighPriorityGesture\b"#] where CloudKitStructureTests.hits(pattern, in: text) {
                failures.append("\(path) activates something past its buttons: \(pattern)")
            }
        }
        return failures
    }

    @Test func everyAnswerAndSendGoesThroughTheOneGate() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.gateFailures(app).isEmpty, "\(Self.gateFailures(app))")
        func change(_ path: String, _ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, path) { $0.replacingOccurrences(of: old, with: new) }
        }
        ReplyStructureTests.checkCanaries([
            ("the gate's answer not used", change(Self.gateFile, "if gate.takes(use) { action() }", "_ = gate.takes(use); action()")),
            ("a touch taken for one on the control", change(Self.gateFile, "isOnControl: isOnControl)", "isOnControl: true)")),
            ("a sheet that leaves still at rest", change(Self.gateFile, "            super.viewWillDisappear(animated)\n            gate.comesToRest(false)\n",
                                                         "            super.viewWillDisappear(animated)\n")),
            ("a control on no window at rest", change(Self.gateFile, "guard let spot, let window = spot.window else { return true }",
                                                      "guard let spot, let window = spot.window else { return false }")),
            ("an answer beside the gate", change(Self.screenFile, "GatedButton(target: target, bytes: Array(decoded.command.utf8), terms: terms, action: allow)",
                                                 "Button(action: allow)")),
            ("Send beside the gate", change(Self.replyFile, "GatedButton(target: card.slot, bytes: composer.bytes, terms: terms, action: { send(card.slot) })",
                                            "Button(action: { send(card.slot) })")),
            ("Send as the field ends", change(Self.replyFile, "            .disabled(!card.canSend)\n",
                                              "            .disabled(!card.canSend)\n            .onSubmit { send(card.slot) }\n")),
            ("an answer as an action of the card", change(Self.screenFile, "        .accessibilityLabel(Self.spoken(request, decoded))\n",
                                                          "        .accessibilityLabel(Self.spoken(request, decoded))\n        .accessibilityAction { allow() }\n")),
            ("the replies told the app is always active", change(Self.replyFile, "waiting: waiting, terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active)",
                                                                 "waiting: waiting, terms: TouchTerms(clock: touchClock, isActive: true)")),
            ("an answer from the main screen", ReplyStructureTests.mutate(app, "\(CloudKitStructureTests.appDir)/Screen/ReceiverScreen.swift") {
                $0 + "\n@MainActor func spare(inbox: RequestInbox, id: PromptID) async { await inbox.deny(id) }" }),
            // #442: the pairing's Codes Match, and its way out.
            ("Codes Match beside the gate", change(Self.pairingFile, Self.codesMatchGate, "Button(action: confirm)")),
            ("Codes Match given a second way to activate", change(Self.pairingFile, "                    Label(Self.matchTitle, systemImage: Self.matchSymbol)\n                }\n",
                                                                  "                    Label(Self.matchTitle, systemImage: Self.matchSymbol)\n                }\n"
                                                                      + "                .keyboardShortcut(.defaultAction)\n")),
            ("the pairing sheet told the app is always active", change(Self.pairingFile, "terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active)",
                                                                       "terms: TouchTerms(clock: touchClock, isActive: true)")),
            ("Codes Don't Match behind the gate", change(Self.pairingFile, "Button(action: cancel) {",
                                                         "GatedButton(target: [], bytes: [], terms: terms, action: cancel) {")),
            ("the pairing confirmed from elsewhere", ReplyStructureTests.mutate(app, "\(CloudKitStructureTests.appDir)/Settings/SettingsScreen.swift") {
                $0 + "\n@MainActor func spare(ceremony: PairingCeremony) { ceremony.confirmCodesMatch() }" }),
            ("the confirm handed on a second time", change(Self.pairingFile, "Button(action: again) {", "Button(action: confirm) {")),
        ], app, Self.gateFailures)
    }

    // MARK: The keyboard's row (#415)

    /// Done's one action, whole, and the app's one site that puts a keyboard
    /// away.
    static let doneLine = "done = UIButton(type: .system, primaryAction: UIAction(title: Self.title) { [weak field] _ in field?.resignFirstResponder() })"
    /// What the field tells its coordinator: that its text changed, and that
    /// its editing began and ended.
    static let fieldMethods: [String: [String: Int]] = ["Screen/ReplyScreen.swift": [
        "func textViewDidChange(_ textView: UITextView) {": 1, "func textViewDidBeginEditing(_ textView: UITextView) {": 1,
        "func textViewDidEndEditing(_ textView: UITextView) {": 1,
    ]]
    /// UIKit's other ways to act on a touch, a key or an accessibility action.
    static let wayWords: [String] = [
        #"\baddTarget\b"#, #"\baddAction\b"#, #"\b(?:UI)?\w*GestureRecognizer\w*"#, #"\b(?:UIKeyCommand|keyCommands|addKeyCommand)\b"#,
        #"\b(?:presses|touches)(?:Began|Changed|Ended|Cancelled)\b"#, #"\b(?:accessibilityCustomActions|UIAccessibilityCustomAction)\b"#,
        #"\baccessibilityActivate\b"#, #"\bsendActions?\b"#, #"\b(?:UIMenu|menu|UIContextMenuInteraction|UIEditMenuInteraction)\b"#,
    ]
    /// What the keyboard's file never names: nothing of it can send.
    static let sendingWords = #"\b(?:send\w*|board|composer|gate|signer|terms|Reply(?:Board|Composer|Signer|Writer|Card)\w*|GatedButton|TouchGate|TouchShield|TouchTerms)\b"#

    static func rowFailures(_ app: [Source]) -> [String] {
        let code: [Source] = ReplyStructureTests.code(app)
        let done: [String: [String: Int]] = ["Screen/ReplyFieldParts.swift": [doneLine: 1]]
        var failures: [String] = ReplyStructureTests.sites(#"\bUIAction\b"#, done, app, rule: "the keyboard's row has one action")
        failures += ReplyStructureTests.sites(#"\b(?:resignFirstResponder|endEditing)\b"#, done, app, rule: "Done alone puts the keyboard away")
        failures += ReplyStructureTests.sites(#"\bfunc\s+(?:textView|scrollView)\w*"#, fieldMethods, app, rule: "the field tells three things")
        for (path, text) in code where [replyFile, fieldFile].contains(path) {
            failures += wayWords.filter { CloudKitStructureTests.hits($0, in: text) }.map { "\(path) acts another way: \($0)" }
        }
        let row: String = code.first { $0.path == fieldFile }?.text ?? ""
        if row.isEmpty || CloudKitStructureTests.hits(sendingWords, in: row) { failures.append("the keyboard's file names what sends") }
        return failures
    }

    @Test func theKeyboardsDoneIsTheRowsOneWayToAct() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.rowFailures(app).isEmpty, "\(Self.rowFailures(app))")
        func plant(_ path: String, _ text: String) -> [Source] { ReplyStructureTests.mutate(app, path) { $0 + "\n" + text } }
        func change(_ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, Self.fieldFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        ReplyStructureTests.checkCanaries([
            ("a second action", plant(Self.fieldFile, "@MainActor let spare = UIAction { _ in }")),
            ("Done that types", change("field?.resignFirstResponder() })", "field?.resignFirstResponder(); field?.insertText(\"\\n\") })")),
            ("Done that leaves the keyboard", change("field?.resignFirstResponder() })", "_ = field })")),
            ("a tap on the row", plant(Self.fieldFile, "@MainActor func spare(v: UIView) { v.addGestureRecognizer(UITapGestureRecognizer()) }")),
            ("a fourth thing the field tells", ReplyStructureTests.mutate(app, Self.replyFile) {
                $0.replacingOccurrences(of: "        func textViewDidEndEditing(", with: "        func textViewDidChangeSelection(_ textView: UITextView) {}\n\n        func textViewDidEndEditing(") }),
            ("send named beside Done", plant(Self.fieldFile, "@MainActor func spare(send: () -> Void) { send() }")),
            ("a second site that puts the keyboard away", plant(PendingRequestScreenTests.screenFile, "@MainActor func spare(v: UIView) { v.endEditing(true) }")),
            // #449: a field that leaves keeps the focus it has.
            ("the focus given up at the field's removal", ReplyStructureTests.mutate(app, Self.replyFile) {
                $0.replacingOccurrences(of: "        coordinator.cover?.ends(view)\n", with: "        coordinator.cover?.ends(view)\n        view.resignFirstResponder()\n") }),
        ], app, Self.rowFailures)
        #expect(Self.rowFailures(plant(Self.fieldFile, "/// never a UIMenu, never a send\nlet spareSender = 1")).isEmpty)
    }
}
