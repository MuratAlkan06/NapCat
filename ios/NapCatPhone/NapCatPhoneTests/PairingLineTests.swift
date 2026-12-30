import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The phone's key items: each read of them counted, and none answered while
/// `refuses`.
final class RefusingKeyStore: SigningKeyStore, @unchecked Sendable {
    private let store: MemorySigningKeyStore
    private let lock = NSLock()
    private var count = 0
    private var isRefusing = false

    init(_ store: MemorySigningKeyStore) { self.store = store }

    var reads: Int { lock.withLock { count } }
    var refuses: Bool {
        get { lock.withLock { isRefusing } }
        set { lock.withLock { isRefusing = newValue } }
    }

    func read(_ slot: KeySlot) -> SigningKeyRead {
        let isRefused: Bool = lock.withLock {
            count += 1
            return isRefusing
        }
        return isRefused ? .failed(status: -1) : store.read(slot)
    }

    func write(_ key: StoredSigningKey, to slot: KeySlot) -> Bool { store.write(key, to: slot) }
    func delete(_ slot: KeySlot) -> Bool { store.delete(slot) }
}

/// What the main screen says of this iPhone's pairing (#453): the line for
/// each state, over an inbox whose key changes; what Unsigned says to do in
/// each; where the line stands, how it is drawn, spoken and read; and, over the
/// main screen itself, when that state is read again. Fakes only.
@MainActor @Suite struct PairingLineTests {
    typealias F = RequestFixtures

    nonisolated static let now = ReceiverScreenTests.ageStart
    nonisolated static let healths = SettingsScreenTests.healths
    nonisolated static let kinds = AnswerLineTests.kinds

    // MARK: The table

    nonisolated static func warned(_ text: String) -> PhoneLine { PhoneLine(text: text, severity: .warning) }

    nonisolated static let note = PhoneLine(text: "Unpaired — pair this iPhone with your Mac to answer prompts here", severity: .info)
    nonisolated static let warning = warned("Changed — Face ID changed since pairing; if answering fails, pair again with your Mac")
    nonisolated static let changedWithNoKind = warned("Changed — your biometrics changed since pairing; if answering fails, pair again with your Mac")
    nonisolated static let stopped = warned("Unpaired — Face ID changed, so this iPhone's key stopped working; pair again with your Mac")
    nonisolated static let pairAgain = warned("Unpaired — this iPhone's pairing can't be used anymore; pair again with your Mac")
    nonisolated static let unreadable = warned("Unpaired — this iPhone couldn't read its key; if this stays, pair again with your Mac")

    /// The line for each state, on an iPhone with this biometric or with none.
    nonisolated static func table(_ kind: BiometryKind?) -> [(key: PhoneKeyring.Health, line: PhoneLine?)] {
        let changed: String = kind.map { "\($0.name) changed" } ?? "your biometrics changed"
        return [
            (.paired, nil),
            (.enrollmentChanged, warned("Changed — \(changed) since pairing; if answering fails, pair again with your Mac")),
            (.unpaired(.neverPaired), note),
            (.unpaired(.enrollmentChanged), warned("Unpaired — \(changed), so this iPhone's key stopped working; pair again with your Mac")),
            (.unpaired(.pairAgain), pairAgain), (.unpaired(.unreadable), unreadable),
        ]
    }

    @Test(arguments: kinds) func eachStateOfThePairingGivesItsLine(_ kind: BiometryKind?) {
        let table = Self.table(kind)
        #expect(table.count == Self.healths.count)
        for key in Self.healths {
            let want: [PhoneLine?] = table.filter { $0.key == key }.map(\.line)
            let line: PhoneLine? = PairingLine.line(for: key, kind)
            #expect(want == [line], "\(key)")
            #expect((line == nil) == (key == .paired), "\(key)")
            let failures: [String] = line.map { ListStateTests.captionRegisterFailures($0.text) } ?? []
            #expect(failures.isEmpty, "\(failures)")
        }
    }

    /// The words a prompt has for a state are the main screen's too. Where the
    /// main screen has its own they keep to the prompt's: with no biometric to
    /// name the same sentence with "your biometrics" for the name, and for a key
    /// that could not be read the same cause with a step of its own.
    @Test func thePromptsWordsAreTheMainScreensToo() throws {
        #expect(PairingLine.line(for: .enrollmentChanged, .faceID) == Self.warning)
        #expect(PairingLine.line(for: .enrollmentChanged, nil) == Self.changedWithNoKind)
        for kind in BiometryKind.allCases {
            let prompts: PhoneLine = PendingRequestScreen.enrollmentChanged(kind)
            #expect(PairingLine.line(for: .enrollmentChanged, kind) == prompts, "\(kind)")
            #expect(prompts.text.replacingOccurrences(of: kind.name, with: "your biometrics") == Self.changedWithNoKind.text, "\(kind)")
        }
        for kind in Self.kinds {
            for reason in [PhoneKeyring.UnpairedReason.enrollmentChanged, .pairAgain] {
                #expect(PairingLine.line(for: .unpaired(reason), kind) == PendingRequestScreen.unpaired(reason, kind), "\(reason)")
            }
            let prompts: [String] = PendingRequestScreen.unpaired(.unreadable, kind).text.components(separatedBy: "; ")
            #expect(prompts == ["Unpaired — this iPhone couldn't read its key", "answer on your Mac"])
            let own: String = try #require(PairingLine.line(for: .unpaired(.unreadable), kind)).text
            #expect(own.components(separatedBy: "; ") == [prompts[0], "if this stays, pair again with your Mac"])
        }
    }

    /// One severity for one state, on the main screen and in Settings.
    @Test(arguments: kinds) func theSeverityIsTheOneSettingsGives(_ kind: BiometryKind?) {
        for key in Self.healths {
            let settings: PhoneSeverity = SettingsScreen.pairingStatus(key, kind).severity
            #expect(PairingLine.line(for: key, kind)?.severity ?? .nominal == settings, "\(key)")
        }
    }

    // MARK: Unsigned

    /// What Unsigned says for a state of the pairing, wherever it is said: the
    /// prompt's note, the title over it, what VoiceOver is told as it comes, the
    /// line under the waiting card and that row's words. The title's word and
    /// the haptic are the same for every state.
    @Test(arguments: healths) func unsignedSaysTheSameEverywhere(_ key: PhoneKeyring.Health) throws {
        let want: PhoneLine = try #require(AnswerLineTests.unsignedBy.first { $0.key == key }).line
        let until: Date = Self.now.addingTimeInterval(240)
        let unsigned: RequestStatus = .pending(until: until, note: .unsigned)
        #expect(unsigned.note(key: key) == want)
        let title: PhoneLine? = PendingRequestScreen.titleLine(unsigned, at: Self.now, key: key, biometric: .faceID)
        #expect(title == want)
        #expect(title.map(PromptTitle.word) == "Unsigned")
        for verdict in ApprovalWire.Verdict.allCases {
            let old: RequestStatus = .confirming(verdict)
            #expect(PendingRequestScreen.announcement(from: old, to: unsigned, at: Self.now, key: key) == want.spoken)
            #expect(PendingRequestScreen.feel(from: old, to: unsigned, at: Self.now, key: key) == .error)
        }
        let later: RequestStatus = .pending(until: until.addingTimeInterval(-60), note: .unsigned)
        #expect(PendingRequestScreen.announcement(from: later, to: unsigned, at: Self.now, key: key) == nil, "a note that stands is not told again")
        let line: PhoneLine? = AnswerLineTests.line(.pending(until: until), .unsigned, nil, key: key)
        #expect(line == want)
        let row: String = ReceiverScreen.spoken(ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 2), line: line, at: Self.now)
        #expect(row.hasPrefix("Error: \(want.text). Bash permission prompt, "), "\(row)")
        // The step the prompt's own line names there, or no answer at all.
        let prompts: PhoneLine? = PendingRequestScreen.offer(for: unsigned, biometry: .available(.faceID), key: key).caption
        #expect(want.text.hasSuffix("try again") == ApprovalsSwitch.isCommitted(key))
        if key == .unpaired(.unreadable) { #expect(prompts?.text.hasSuffix("; answer on your Mac") == true && want.text.hasSuffix("; answer on your Mac")) }
    }

    // MARK: Over the inbox

    /// An inbox over key items a test changes, with its main screen's line.
    @MainActor struct World {
        let clock = TestClock()
        let gate = ScriptedBiometricGate()
        let keys = PhoneKeyringTests.World()
        let items: RefusingKeyStore
        let keyring: PhoneKeyring
        let request: PendingRequest
        let inbox: RequestInbox

        init(readsPrompts: Bool = true) throws {
            items = RefusingKeyStore(keys.store)
            keyring = PhoneKeyring(store: items, enclave: keys.enclave, enrollment: PhoneKeyringTests.Enrollment(world: keys))
            request = F.request(1, createdAt: clock.now)
            let source: ScriptedPromptSource? = readsPrompts ? ScriptedPromptSource(snapshots: [[request]]) : nil
            _ = keyring.makeProvisional(pinning: keys.mac)
            #expect(keyring.commitProvisional(pinning: keys.mac))
            inbox = RequestInbox(writer: RecordingDecisionWriter(), biometrics: gate, keyring: keyring, prompts: source, clock: { [clock] in clock.now })
        }

        /// What the root hands the main screen.
        var line: PhoneLine? { PairingLine.line(for: inbox.keyHealth, inbox.biometry.kind) }
        /// What the main screen says under the prompt.
        var answerLine: PhoneLine? { inbox.answerLines(at: clock.now).first?.line }
        var isHeld: Bool { inbox.entries[request.id] != nil }

        /// Paired again, under the biometrics enrolled now.
        func pairsAgain() {
            items.refuses = false
            _ = keyring.makeProvisional(pinning: keys.mac)
            #expect(keyring.commitProvisional(pinning: keys.mac))
        }

        /// The key would not sign, and the enrolled biometrics have changed.
        func willUnpairItself() throws {
            keys.enclave.killed = [try #require(keys.committedBlock())]
            keys.enrolled = PhoneKeyringTests.after
        }
    }

    /// How the key state comes to be read again: with the prompts, or as the
    /// main screen comes into view, with a source of prompts and with none.
    enum Read: CaseIterable, Sendable { case withThePrompts, inView, inViewWithNoSource }

    /// What happens to a pairing, and the line that says so.
    static let breaks: [(line: PhoneLine, happens: @MainActor (World) -> Void)] = [
        (warning, { $0.keys.enrolled = PhoneKeyringTests.after }),
        (note, { _ = $0.items.delete(.committed) }),
        (pairAgain, { _ = $0.items.write(StoredSigningKey(itemData: Data("another form".utf8), enrollment: nil), to: .committed) }),
        (unreadable, { $0.items.refuses = true }),
    ]

    /// No line while it is paired; its line once the biometrics have changed,
    /// the key is gone, can't be used or can't be read; none once it is paired
    /// again. With the switch on and off, whichever read finds it.
    @Test(arguments: [true, false], Read.allCases) func theLineFollowsTheKeyState(_ switchedOn: Bool, _ read: Read) async throws {
        for (line, happens) in Self.breaks {
            let world = try World(readsPrompts: read != .inViewWithNoSource)
            func reads() async {
                if read == .withThePrompts { await world.inbox.syncPrompts(switchedOn: switchedOn) } else { world.inbox.refreshKeyHealth() }
            }
            await world.inbox.syncPrompts(switchedOn: switchedOn)
            #expect(world.isHeld == (switchedOn && read != .inViewWithNoSource))
            await reads()
            #expect(world.line == nil, "paired")
            happens(world)
            await reads()
            #expect(world.line == line)
            world.pairsAgain()
            await reads()
            #expect(world.line == nil, "paired again, after '\(line.text)'")
        }
    }

    /// An answer whose signing unpaired the phone: the prompt stays with its
    /// Unsigned note, beside the pairing's line, as the main screen comes into
    /// view. A read of the prompts empties the list, and the line stays.
    @Test(arguments: [true, false]) func theLineStaysOnceThePromptHasGone(_ readsPrompts: Bool) async throws {
        let world = try World(readsPrompts: readsPrompts)
        await world.inbox.syncPrompts(switchedOn: true)
        if !readsPrompts { world.inbox.receive([world.request]) }
        try world.willUnpairItself()
        await world.inbox.allow(world.request.id)
        for what in ["with the answer", "in view"] {
            #expect(world.isHeld && world.inbox.pendingRequests == [world.request], "\(what)")
            #expect(world.answerLine == AnswerLineTests.unsignedPairAgain, "\(what)")
            #expect(world.line == Self.stopped, "\(what)")
            world.inbox.refreshKeyHealth()
        }
        await world.inbox.syncPrompts(switchedOn: true)
        #expect(world.isHeld == !readsPrompts, "the prompts are read where there is a source of them")
        #expect(world.line == Self.stopped)
        if readsPrompts { #expect(world.answerLine == nil) }
    }

    /// The key can't be read once the match is given: the answer ends Unsigned,
    /// and the note and the prompt's own line both say to answer on the Mac.
    @Test(arguments: ApprovalWire.Verdict.allCases) func aKeyThatCannotBeReadSaysToAnswerOnTheMac(_ verdict: ApprovalWire.Verdict) async throws {
        let world = try World()
        await world.inbox.syncPrompts(switchedOn: true)
        world.gate.during = { world.items.refuses = true }
        switch verdict {
        case .allow: await world.inbox.allow(world.request.id)
        case .deny: await world.inbox.deny(world.request.id)
        }
        let status: RequestStatus = try #require(world.inbox.status(of: world.request.id))
        #expect(world.inbox.entries[world.request.id]?.answer == .unsigned && world.keys.enclave.signed.isEmpty)
        #expect(world.inbox.keyHealth == .unpaired(.unreadable))
        #expect(status.note(key: world.inbox.keyHealth) == AnswerLineTests.unsignedOnTheMac && world.answerLine == AnswerLineTests.unsignedOnTheMac)
        #expect(PendingRequestScreen.offer(for: status, biometry: world.inbox.biometry, key: world.inbox.keyHealth).caption
                == Self.warned("Unpaired — this iPhone couldn't read its key; answer on your Mac"))
        #expect(world.line == Self.unreadable)
        // It reads again: the note says to try again, with the answers back.
        world.items.refuses = false
        world.inbox.refreshKeyHealth()
        #expect(world.answerLine == AnswerLineTests.unsigned && world.line == nil)
    }

    /// A reply's match that unpaired the phone: the main screen says so once it
    /// comes into view.
    @Test func aReplysMatchThatUnpairedThePhoneIsSaidInView() async throws {
        let replying = try await MatchAfterBackgroundTests.Replying()
        func line() -> PhoneLine? { PairingLine.line(for: replying.inbox.keyHealth, replying.inbox.biometry.kind) }
        let keys: PhoneKeyringTests.World = replying.world.keys
        keys.enclave.killed = [try #require(keys.committedBlock())]
        keys.enrolled = PhoneKeyringTests.after
        let task = try await replying.ask()
        replying.gate.confirmFirst()
        await task.value
        #expect(replying.signatures == 1 && replying.saves.handed.isEmpty && keys.committed() == nil, "vacuity: the phone unpaired itself")
        #expect(line() == nil, "the line as last read")
        replying.inbox.refreshKeyHealth()
        #expect(line() == Self.stopped)
    }

    /// A signature that went through after the biometrics changed: the line goes
    /// once the main screen comes into view.
    @Test func aSignatureThatWentThroughEndsTheLineInView() async throws {
        let world = try World()
        await world.inbox.syncPrompts(switchedOn: true)
        world.keys.enrolled = PhoneKeyringTests.after
        world.inbox.refreshKeyHealth()
        #expect(world.line == Self.warning)
        await world.inbox.allow(world.request.id)
        #expect(world.inbox.status(of: world.request.id) == .sent(.allow))
        #expect(world.line == Self.warning, "the line as last read")
        world.inbox.refreshKeyHealth()
        #expect(world.line == nil)
    }

    // MARK: Its place

    /// It never moves what waits: the prompt, the ended prompt's row and the
    /// replies look the same, in the same place, with the line and without it.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5], [note, warning])
    func theLineLeavesWhatWaitsInItsPlace(_ text: DynamicTypeSize, _ line: PhoneLine) async throws {
        func shown(_ line: PhoneLine?) async throws -> (picture: Picture, top: Int, ends: [Int]) {
            let screen = ReceiverScreenTests.screen(.connected, waiting: true, ended: true, replies: 2, pairing: line)
            // As tall as a picture of it can be, at three pixels a point.
            let live = try LiveView(screen, size: CGSize(width: 440, height: 2700), text: text)
            defer { live.close() }
            let picture = try await live.picture()
            let top = Int((try #require(live.listTop) * live.scale).rounded())
            let ink: UInt32 = PaletteLint.SRGB(ThemeID.fallback.theme.ink, .light).hex
            let across = Int((440 - 2 * ThemeID.fallback.theme.margin - 4) * live.scale)
            let edges: [Int] = picture.rows(holding: ink, atLeast: across, in: top..<picture.height)
            // The last row of each edge: a card's upper one, then its lower.
            return (picture, top, edges.filter { !edges.contains($0 + 1) }.map { $0 - top })
        }
        let (without, with) = (try await shown(nil), try await shown(line))
        // The waiting card, the ended prompt's and the replies': six edges.
        try #require(without.ends.count >= 8 && with.ends.count == without.ends.count + 2, "vacuity: \(without.ends) \(with.ends)")
        #expect(zip(without.ends, with.ends).prefix(6).allSatisfy { abs($0 - $1) <= 1 }, "\(without.ends) \(with.ends)")
        #expect(abs(without.ends[7] - with.ends[7]) > 20, "vacuity: the next card is another one")
        try #require(with.top == without.top)
        // Told apart outside the expectation: a failure prints no pixel.
        let looksTheSame: Bool = with.picture.looksLike(without.picture, in: with.top..<(with.top + with.ends[5]))
        #expect(looksTheSame, "down to the replies' lower edge")
    }

    /// On the main screen itself, with every block there is over and under it:
    /// VoiceOver has it as one element, its severity first, after the replies
    /// and before the no-push card; it is no button; and its glyph is drawn in
    /// its severity's color.
    @Test(arguments: [note, warning]) func theLineStandsInItsPlace(_ line: PhoneLine) async throws {
        let size = CGSize(width: 375, height: 1400)
        func screen(_ line: PhoneLine?) -> ReceiverScreen {
            ReceiverScreenTests.screen(.pushNotSetUp, waiting: true, ended: true, replies: 2, pairing: line)
        }
        let color: UInt32 = PaletteLint.SRGB(ThemeID.fallback.theme.tint(for: line.severity), .light).hex
        func tinted(_ line: PhoneLine?) async throws -> Int {
            let live = try LiveView(screen(line), size: size)
            defer { live.close() }
            let picture = try await live.picture()
            return (0..<picture.height).reduce(0) { $0 + picture.count(color, x: 0..<picture.width, y: $1) }
        }
        let (without, with) = (try await tinted(nil), try await tinted(line))
        #expect(with > without + 50, "the glyph: \(without), \(with)")
        try await Accessible.on {
            let live = try LiveView(screen(line), size: size)
            defer { live.close() }
            #expect(try await Accessible.wait(live) { Accessible.words(live.window).contains(line.spoken) }, "\(Accessible.words(live.window))")
            let words: [String] = Accessible.words(live.window)
            #expect(words.filter { $0.contains(line.text) } == [line.spoken], "one element, once: \(words)")
            let places: [Int?] = [words.firstIndex { $0.hasPrefix("Bash permission prompt, ") }, words.firstIndex { $0.contains("The prompt came ") },
                                  words.firstIndex(of: ReceiverScreen.repliesLine(2)), words.firstIndex(of: line.spoken),
                                  words.firstIndex(of: NoPushRow.line.spoken)]
            let found: [Int] = places.compactMap { $0 }
            #expect(found.count == places.count && found == found.sorted(), "\(words)")
            let buttons: [String] = Accessible.buttons(live.window).compactMap(\.accessibilityLabel)
            #expect(buttons.count == 3 && !buttons.contains { $0.contains(line.text) }, "\(buttons)")
        }
    }

    // MARK: Drawn whole

    /// On the main screen itself at the narrow width, at every text size, each
    /// line is drawn whole on its card, and each of Unsigned's under its prompt:
    /// every character, no word broken, inside its place.
    @Test(arguments: DynamicTypeSize.allCases) func theLinesAreDrawnWhole(_ text: DynamicTypeSize) async throws {
        let theme: Theme = ThemeID.fallback.theme
        let request = F.request(1, createdAt: .now.addingTimeInterval(-120))
        var pages: [(line: PhoneLine, unsigned: PhoneLine)] = []
        for (key, kind) in Self.healths.flatMap({ key in Self.kinds.map { (key, $0) } }) {
            guard let line = PairingLine.line(for: key, kind), !pages.contains(where: { $0.line == line }) else { continue }
            pages.append((line, try #require(AnswerLineTests.unsignedBy.first { $0.key == key }).line))
        }
        #expect(pages.count == 11 && Set(pages.map(\.unsigned.text)).count == 3)
        for (line, unsigned) in pages {
            let screen = ReceiverScreen(alerts: [], connection: .connected, fetch: .fetched, requests: [request],
                                        answerLines: [AnswerLine(request: request, line: unsigned, hasEnded: false)], pairingLine: line)
            let texts: [TextProbe.Drawn] = try await TextProbe.live(screen, size: CGSize(width: 375, height: 3000), text: text)
            for (string, inset) in [(line.text, theme.margin + theme.rowPadding), (unsigned.text, theme.margin)] {
                let last: Int = string.utf16.count - 1
                let drawn: [TextProbe.Drawn] = texts.filter {
                    $0.lines.flatMap { $0 }.max() == last && $0.frame.minX >= inset - 1 && $0.frame.maxX <= 375 - inset + 1
                }
                let whole: [TextProbe.Drawn] = drawn.filter { text in
                    let there: Set<Int> = Set(text.lines.flatMap { $0 })
                    return string.utf16.enumerated().allSatisfy { $0.element == 0x20 || there.contains($0.offset) } && text.broken(in: string).isEmpty
                }
                #expect(!whole.isEmpty, "'\(string)': \(drawn.map { $0.broken(in: string) }), \(texts.map(\.frame))")
            }
        }
    }

    // MARK: The source

    typealias Source = CloudKitStructureTests.Source
    static let modelFile = "\(CloudKitStructureTests.appDir)/Model/PairingLine.swift"
    static let rootFile = SettingsReachabilityTests.rootFile
    static let screenFile = ListStateTests.screenFile

    /// What the line's own file names nowhere: the keyring, a store of keys, a
    /// read of the key, a match, the inbox, a task, a timer, a store.
    static let banned: [String] = [
        #"\bkeyring\b|\bPhoneKeyring\b(?!\s*\.\s*Health\b)|KeyStore\b|\bKeySlot\b|Keychain"#, #"\bhealth\s*\(|\brefreshKeyHealth\b"#,
        #"\bLA[A-Z]\w*|LocalAuthentication|\bBiometric(?:Gate|Match|Availability)\b"#, #"(?i)inbox"#, #"\bTask\b|\basync\b|\bawait\b"#,
        PushWiringTests.timerWords, #"\b(?:UserDefaults|AppStorage|FileManager|SwiftData|CoreData)\b"#,
    ]
    /// The main screen comes into view: the root's one trigger for it, whole.
    static let inViewHead = ".onChange(of: sheet == nil && scenePhase == .active) { _, isInView in"
    static let inViewBody = "if isInView { inbox.refreshKeyHealth() }"
    /// Where the inbox is asked to read the key state again.
    static let refreshSites: [String: [String: Int]] = [
        "Model/RequestInbox.swift": ["func refreshKeyHealth() {": 1, "refreshKeyHealth()": 3],
        "Screen/PendingRequestSheet.swift": ["inbox.refreshKeyHealth()": 1],
        "NapCatPhoneApp.swift": [inViewBody: 1],
    ]
    /// Where the key itself is read for where the pairing stands.
    static let healthSites: [String: [String: Int]] = [
        "Model/PhoneKeyring.swift": ["func health() -> Health {": 1],
        "Model/RequestInbox.swift": ["self.keyHealth = keyring.health()": 1, "let current = keyring.health()": 1],
        "Model/ReplyComposer.swift": ["pushes == nil || RepliesSwitch.effective(stored: switchedOn == true, keyHealth: keyring.health())": 1],
        "Live/LivePairing.swift": ["func health() -> PhoneKeyring.Health {": 1, "keyring.health()": 1],
        "Settings/SettingsScreen.swift": ["approvalsSection(pairing.health())": 1, "repliesSection(pairing.health())": 1,
                                          "let keyHealth = pairing.health()": 1],
    ]
    /// Where what the inbox last read is handed on.
    static let handedSites: [String: [String: Int]] = [
        "NapCatPhoneApp.swift": ["pairingLine: PairingLine.line(for: inbox.keyHealth, inbox.biometry.kind),": 1, ".onChange(of: inbox.keyHealth) { _, _ in": 1],
        "Screen/PendingRequestSheet.swift": [
            "key: inbox.keyHealth, readOnly: inbox.isReadOnly,": 1,
            "PromptTitle(line: status.flatMap { PendingRequestScreen.titleLine($0, at: now, key: inbox.keyHealth, biometric: inbox.biometry.kind) })": 1],
    ]
    static let card = "if let pairingLine { section(.pairingLine) { CaptionLine(line: pairingLine).outcomeLines().themedCard(castsShadow: false) } } "
        + "if connection.showsNoPushRow {"

    static func failures(_ app: [Source]) -> [String] {
        let model: [Source] = app.filter { $0.path == modelFile }, screen: [Source] = app.filter { $0.path == screenFile }
        guard model.count == 1, screen.count == 1 else { return ["a file moved (the lock would be vacuous)"] }
        let line: String = ReplyStructureTests.code(model)[0].text
        var failures: [String] = banned.filter { CloudKitStructureTests.hits($0, in: line) }.map { "'\($0)' in \(modelFile)" }
        failures += ReplyStructureTests.pinned(inViewHead, inViewBody, in: rootFile, app, what: "the key state read as the main screen comes into view")
        failures += ReplyStructureTests.sites(#"\brefreshKeyHealth\b"#, refreshSites, app, rule: "the key state is read again at these sites alone")
        failures += ReplyStructureTests.sites(#"\bhealth\s*\("#, healthSites, app, rule: "the key is read for it at these sites alone")
        failures += ReplyStructureTests.sites(#"\binbox\s*\.\s*keyHealth\b"#, handedSites, app, rule: "the state the inbox holds is handed on at these sites alone")
        if !SettingsReachabilityTests.flat(screen[0].text).contains(card) { failures.append("the line's card — exactly as pinned") }
        failures += ReplyStructureTests.sites(PromptTitleTests.controls, AnswerLineTests.buttons, screen, rule: "no control comes with the line")
        if CloudKitStructureTests.hits(#"(?i)inbox"#, in: ReplyStructureTests.code(screen)[0].text) { failures.append("\(screenFile) names the inbox") }
        for (path, text) in ReplyStructureTests.code(app) where CloudKitStructureTests.hits(#"\bkey\s*:\s*PhoneKeyring\s*\.\s*Health\s*\??\s*="#, in: text) {
            failures.append("\(path) lets a caller leave out where the pairing stands")
        }
        return failures
    }

    /// The line is made from what the inbox holds, and the inbox is asked to
    /// read it again at one line of the root, as the main screen comes into
    /// view; the line's file reads nothing, and its card is only read.
    @Test func theLineReadsNoKeyAndIsNoControl() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.failures(app).isEmpty, "\(Self.failures(app))")
        func change(_ path: String, _ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, path) { $0.replacingOccurrences(of: old, with: new) }
        }
        let trigger: String = "        \(Self.inViewHead)\n            \(Self.inViewBody)\n        }\n"
        let scene: String = "            guard phase == .active else { return }\n"
        let card: String = "CaptionLine(line: pairingLine).outcomeLines().themedCard(castsShadow: false)"
        let screens: String = PendingRequestScreenTests.screenFile
        ReplyStructureTests.checkCanaries([
            ("the line read through the live pairing", change(Self.rootFile, "PairingLine.line(for: inbox.keyHealth,",
                                                              "PairingLine.line(for: inbox.pairing?.health() ?? .paired,")),
            ("the key state read through the live pairing in view", change(Self.rootFile, Self.inViewBody, "if isInView { _ = inbox.pairing?.health() }")),
            ("a read asked for where the line is made", ReplyStructureTests.mutate(app, Self.modelFile) {
                $0 + "\n@MainActor func spare(_ requests: RequestInbox) { requests.refreshKeyHealth() }\n" }),
            ("a button on the card", change(Self.screenFile, card, "Button(\"Pair\") {}\n                            \(card)")),
            ("a touch on the card", change(Self.screenFile, card, "\(card).onTapGesture {}")),
            ("a second read in the root", change(Self.rootFile, "            inbox.sheetIs(up: isUp)\n",
                                                 "            inbox.sheetIs(up: isUp)\n            inbox.refreshKeyHealth()\n")),
            ("the read in the scene's own handler", change(Self.rootFile, trigger, "").map {
                $0.path == Self.rootFile ? ($0.path, $0.text.replacingOccurrences(of: scene, with: scene + "            inbox.refreshKeyHealth()\n")) : $0 }),
            ("the read in a task", change(Self.rootFile, Self.inViewBody, "if isInView { Task { inbox.refreshKeyHealth() } }")),
            ("the read in the background too", change(Self.rootFile, "sheet == nil && scenePhase == .active", "sheet == nil")),
            ("the title told that the phone is paired", change(PendingRequestScreenTests.sheetFile, "key: inbox.keyHealth, biometric:", "key: .paired, biometric:")),
            ("a state a caller can leave out", change(screens, "at now: Date, key: PhoneKeyring.Health) -> String? {",
                                                      "at now: Date, key: PhoneKeyring.Health = .paired) -> String? {")),
        ], app, Self.failures)
    }
}

/// The main screen itself (#453), one after the other with its other live
/// tests: its line of the pairing, and the one read of the key state each time
/// it comes into view. Fakes only.
extension RootSheetTests {
    /// The main screen over an inbox with no source of prompts, whose key items
    /// are counted, and a reply board over keys of its own; its scene phase is
    /// the test's.
    @MainActor final class Watched {
        let keys: PhoneKeyringTests.World
        let gate = ScriptedBiometricGate()
        let items: RefusingKeyStore
        let keyring: PhoneKeyring
        let inbox: RequestInbox
        let board: ReplyBoard
        let request: PendingRequest
        let live: LiveView
        let phase = OutcomeFeelTests.Model(ScenePhase.active)
        private let name = "pairing-line-\(UUID().uuidString)"

        init(switchedOn: Bool = true, isPaired: Bool = true) throws {
            let (clock, keys) = (TestClock(Date()), PhoneKeyringTests.World())
            let items = RefusingKeyStore(keys.store)
            let keyring = PhoneKeyring(store: items, enclave: keys.enclave, enrollment: PhoneKeyringTests.Enrollment(world: keys))
            if isPaired { Self.pair(keyring, with: keys.mac) }
            (self.keys, self.items, self.keyring) = (keys, items, keyring)
            let board = ReplyBoardTests.board(try ReplyWorld())
            self.board = board
            request = F.request(1, createdAt: clock.now)
            let inbox = RequestInbox(writer: RecordingDecisionWriter(), biometrics: gate, keyring: keyring, replies: board, clock: { clock.now })
            self.inbox = inbox
            let defaults = try #require(UserDefaults(suiteName: name))
            defaults.set(switchedOn, forKey: ApprovalsSwitch.storageKey)
            live = try LiveView(OutcomeFeelTests.Host(model: phase) { phase in
                ReceiverRoot(feed: NotificationTapTests.feed(), inbox: inbox).defaultAppStorage(defaults).environment(\.scenePhase, phase)
            }, size: CGSize(width: 375, height: 667))
        }

        func close() {
            live.close()
            UserDefaults.standard.removePersistentDomain(forName: name)
        }

        private static func pair(_ keyring: PhoneKeyring, with mac: PinnedMacKey) {
            _ = keyring.makeProvisional(pinning: mac)
            #expect(keyring.commitProvisional(pinning: mac))
        }

        func pairs() { Self.pair(keyring, with: keys.mac) }

        /// A sheet comes up, or the main screen is alone, and that stands.
        func stands(up isUp: Bool) async throws {
            func isThere() -> Bool { (live.window.rootViewController?.presentedViewController != nil) == isUp }
            let came: Bool = try await Accessible.wait(live) { isThere() }
            try await live.run(for: .milliseconds(900))
            try #require(came && isThere(), "a sheet is up: \(!isUp)")
        }

        func opensThePrompt() async throws {
            inbox.receive([request])
            inbox.open(request.id)
            try await stands(up: true)
        }

        func press(_ words: String) throws {
            _ = try #require(Accessible.buttons(live.window, words).first, "\(words)").accessibilityActivate()
        }

        /// The app comes to be `value`, and that stands.
        func becomes(_ value: ScenePhase) async throws {
            phase.value = value
            try await live.run(for: .milliseconds(400))
        }

        /// How often the key items were read while `work` went on.
        func reads(_ work: () async throws -> Void) async throws -> Int {
            let before: Int = items.reads
            try await work()
            return items.reads - before
        }

        /// Whether the main screen comes to say `line` of the pairing, or
        /// nothing of it.
        func says(_ line: PhoneLine?) async throws -> Bool {
            let lines: [String] = PairingLineTests.table(.faceID).compactMap(\.line?.spoken)
            return try await Accessible.wait(live) {
                Accessible.words(live.window).filter { lines.contains($0) } == [line?.spoken].compactMap { $0 }
            }
        }
    }

    /// Read once as any sheet closes while the app is active, and never as one
    /// opens (an open prompt reads for itself, as before).
    @Test func theKeyStateIsReadOnceAsASheetCloses() async throws {
        try await Accessible.on {
            let root = try Watched()
            defer { root.close() }
            try await root.stands(up: false)
            #expect(try await root.reads { try await root.opensThePrompt() } == 1, "the prompt's own read")
            #expect(try await root.reads {
                try root.press(PendingRequestScreen.closeTitle)
                try await root.stands(up: false)
            } == 1, "a prompt's sheet closed")
            #expect(try await root.reads {
                root.board.open()
                try await root.stands(up: true)
            } == 0, "the replies opened")
            #expect(try await root.reads {
                try root.press(ReplySheet.done)
                try await root.stands(up: false)
            } == 1, "the replies closed")
            #expect(try await root.reads {
                try root.press("Settings")
                try await root.stands(up: true)
            } == 0, "Settings opened")
            #expect(try await root.reads {
                try root.press(SettingsScreen.done)
                try await root.stands(up: false)
            } == 1, "Settings closed")
        }
    }

    /// Nothing is read while the app is inactive or in the background, also as
    /// the background closes a prompt's sheet: once the app is active again.
    /// Under a sheet that stays the return reads nothing.
    @Test func theKeyStateIsReadOnlyWhileTheAppIsActive() async throws {
        try await Accessible.on {
            let root = try Watched()
            defer { root.close() }
            try await root.stands(up: false)
            #expect(try await root.reads { try await root.becomes(.inactive) } == 0, "inactive")
            #expect(try await root.reads { try await root.becomes(.active) } == 1, "active again, no sheet up")
            try await root.opensThePrompt()
            #expect(try await root.reads {
                try await root.becomes(.inactive)
                root.inbox.enteredBackground()
                try await root.becomes(.background)
                try await root.stands(up: false)
                try await root.becomes(.inactive)
            } == 0, "the background closed the prompt's sheet")
            #expect(try await root.reads { try await root.becomes(.active) } == 1, "active again")
            try root.press("Settings")
            try await root.stands(up: true)
            for away in [ScenePhase.inactive, .background] {
                #expect(try await root.reads {
                    try await root.becomes(away)
                    try await root.becomes(.active)
                } == 0, "\(away) and active again under Settings")
            }
        }
    }

    /// The main screen says how the pairing stands with the switch on and off,
    /// and with no prompt here: a note where it never was, nothing once it is
    /// paired, a warning once the biometrics have changed, each as the sheet
    /// under which that happened closes.
    @Test(arguments: [true, false]) func theMainScreenSaysHowThePairingStands(_ switchedOn: Bool) async throws {
        try await Accessible.on {
            let root = try Watched(switchedOn: switchedOn, isPaired: false)
            defer { root.close() }
            try await root.stands(up: false)
            #expect(try await root.says(PairingLineTests.note), "\(Accessible.words(root.live.window))")
            let changes: [(happens: () -> Void, line: PhoneLine?)] = [
                ({ root.pairs() }, nil), ({ root.keys.enrolled = PhoneKeyringTests.after }, PairingLineTests.warning),
                ({ root.items.refuses = true }, PairingLineTests.unreadable), ({ root.items.refuses = false }, PairingLineTests.warning),
            ]
            for (happens, line) in changes {
                try root.press("Settings")
                try await root.stands(up: true)
                happens()
                try root.press(SettingsScreen.done)
                try await root.stands(up: false)
                #expect(try await root.says(line), "\(line?.text ?? "nothing"): \(Accessible.words(root.live.window))")
            }
        }
    }

    /// How an answer comes to be Unsigned.
    enum Unsigned: CaseIterable, Sendable { case thePairingStands, thePhoneUnpairedItself, theKeyIsNotRead }

    /// An answer that was not signed says the same on its prompt's sheet, in the
    /// note and in the title, and under the prompt on the main screen.
    @Test(arguments: Unsigned.allCases) func thePromptsSheetAndTheMainScreenSayTheSameOfUnsigned(_ how: Unsigned) async throws {
        try await Accessible.on {
            let root = try Watched()
            defer { root.close() }
            try await root.stands(up: false)
            try await root.opensThePrompt()
            let (unsigned, pairing): (PhoneLine, PhoneLine?)
            switch how {
            case .thePairingStands:
                root.keys.enclave.forced = .notAuthorized
                (unsigned, pairing) = (AnswerLineTests.unsigned, nil)
            case .thePhoneUnpairedItself:
                root.keys.enclave.killed = [try #require(root.keys.committedBlock())]
                root.keys.enrolled = PhoneKeyringTests.after
                (unsigned, pairing) = (AnswerLineTests.unsignedPairAgain, PairingLineTests.stopped)
            case .theKeyIsNotRead:
                root.gate.during = { root.items.refuses = true }
                (unsigned, pairing) = (AnswerLineTests.unsignedOnTheMac, PairingLineTests.unreadable)
            }
            await root.inbox.allow(root.request.id)
            let isSaid: Bool = try await Accessible.wait(root.live) {
                let titles: Int = Accessible.headings(root.live.window).filter { $0.accessibilityLabel == unsigned.spoken }.count
                return titles == 1 && Accessible.words(root.live.window).filter { $0 == unsigned.spoken }.count == 2
            }
            #expect(isSaid, "the title and the note: \(Accessible.words(root.live.window))")
            try root.press(PendingRequestScreen.closeTitle)
            try await root.stands(up: false)
            #expect(try await root.says(pairing), "\(Accessible.words(root.live.window))")
            let rows: [String] = Accessible.words(root.live.window).filter { $0.contains("Unsigned") }
            #expect(rows.count == 1 && rows[0].hasPrefix("\(unsigned.spoken). Bash permission prompt, "), "\(rows)")
        }
    }
}
