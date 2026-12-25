// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import NapCatWire
import Testing

/// F4 slice S-PAIR-C1 (#168): the structure locks over the Mac's pairing —
/// the rules the behaviour tests cannot prove by example. Each is a pure
/// function over the comment-stripped sources of the four targets, and
/// each catches planted canaries, so none can pass vacuously.
///
/// 1. The comparison cannot be skipped: the only road to the paired-key
///    slot's one write is the owner's Codes Match. The state machine returns
///    the commit effect from its Codes Match event alone, on its pinned
///    lines; the shell performs it at one site; the slot's `commit` is the
///    one write of its item; the sheet's Codes Match button is the one
///    caller of the shell's `codesMatch`; and nothing else builds the slot
///    or names the real keychain item behind it.
/// 2. The nonce stays on the screen: one stored nonce (the state machine's,
///    private), handed to the wire's builders and the checks only; what is
///    remembered across launches is the record's NAME; the payload is drawn
///    by the QR view and named nowhere else; no pairing file logs, copies or
///    shows a tooltip.
/// 3. Nothing arms and the verifier stays unwired: no pairing file names the
///    verdict API or the verifier, and no approval file or the verifier
///    names the slot (S-PAIR-C2 wires it, under its own locks). AMENDED for
///    S-PAIR-C2 (#181), deliberately: the slot reaches the decision path as
///    itself, at the verifier's one entry, handed on by the intake — no
///    approval file or the verifier names a pairing type anywhere else,
///    `PairedPhoneRead` included (a C1 security review probe's shape).
///    AMENDED (#316), deliberately: the toggle reads the slot at exactly one
///    site more, the arming check (its parameter, its one read, `.paired`
///    alone, and the one call that hands it on); pairing still arms nothing.
/// 4. The C1 tests touch nothing live.
/// 5. The sheet's keys: Esc ends it in every state; nothing answers Return.
/// 6. The nonce is fresh — the system's random source fills all of it — and
///    the app's controller is the one `makeIfEnabled` builds, whole.
///
/// AMENDED (the C1 security review's R3-R5): lock 1 also keeps the slot's
/// item private to it and pins every name that leads to the real keychain;
/// lock 2 pins every line of the sheet naming the payload and its one image;
/// lock 6 is new.
///
/// AMENDED (S-PAIR-C1.5, #170, the C1 security delta check's follow-ups): lock 1
/// also pins every use of the keychain store's calls and every account it
/// sets (d); lock 6 pins the live record source in the wiring and the
/// remembered name read from the app's own domain; and lock 7 is new:
///
/// 7. Nothing reflects, and the code never prints: no reflection in the four
///    targets but the redactions' own empty mirrors (a); the values holding
///    the nonce or the payload redact themselves, as types (b); and the QR
///    view is named at its sites alone (c).
///
/// AMENDED (S-PAIR-C1.5, the C1.5 security review's R1, R4 and R5): lock 7
/// also bans `descendant` and every `_forEachField…` reader and pins
/// `customMirror` to the redactions (a), redacts the controller, the slot
/// and the keychain store as types (b), and pins the sheet view and bans
/// off-screen rendering (c); lock 1 pins every `kSec…` line of the store.
///
/// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's F-A): lock 7
/// also bans, with no allowed site, every declaration that reaches the
/// runtime by name — `_silgen_name`, `_extern` — and every
/// `swift_reflectionMirror…` name (a). Runtime reflection ignores a type's
/// redaction; these bans, not the redactions, stop the Swift runtime's
/// field reader by name.
///
/// AMENDED (S-PAIR-C1.5, the delta re-check's round 2, F-D): the ObjC
/// runtime's ivar reader ignores the redaction too, so lock 7 also bans
/// the ObjC runtime's C API (`class_…`, `object_…`, `ivar_…` and their kin)
/// and `NSClassFromString`, with no allowed site (a). Raw-pointer reads
/// remain the accepted R-1 residual.
///
/// AMENDED (S-PAIR-C1.5, the delta re-check's round 3, F-F): a class, a
/// selector or a protocol looked up by name reaches what no pinned word
/// names — its S5 built a real container from MenuStateModel, with no
/// CloudKit import, by `Bundle.classNamed` and `NSSelectorFromString`. So
/// lock 7 bans every dynamic lookup by name — `NSClassFromString`,
/// `NSSelectorFromString`, `Selector`, `classNamed`, `NSProtocolFromString` —
/// beside the runtime's C API, with no allowed site (a). What the ObjC bans
/// stop: the runtime's C API (its ivar, method and property readers among
/// it) and lookup by name. Raw-pointer reads remain the accepted R-1
/// residual.
///
/// AMENDED (#240): lock 8 is new —
///
/// 8. Unpair runs after the owner's confirmation, or as Try Again while a
///    refused deletion stands; every Unpair runs the kill switch.
///
/// AMENDED (#247): lock 8 pins every mention of the slot's
/// outstanding-Unpair record, which replaced the controller's in-memory
/// flag; lock 1 pins the slot's item at its new sites and the wiring's new
/// line; lock 4 keeps the C1 tests off the real record; and lock 9 is new —
///
/// 9. The real Unpair record (its file in the approvals folder) is declared
///    in its own file and named by the app's wiring alone, and no test file
///    names it.
///
/// AMENDED (#247): lock 8 runs the kill switch before the slot's Unpair.
///
/// AMENDED (#247): lock 8 binds Try Again to the item the record holds.
///
/// AMENDED (#316): lock 1's wiring line builds the read deadline over the
/// real item; lock 7 counts the deadline among the types that redact
/// themselves; and lock 10 is new —
///
/// 10. The slot's item is read under the deadline: its type is named at its
///     declaration, its initializer's default and the wiring alone, and its
///     code is pinned whole.
///
/// AMENDED (#268): lock 9's real record is built over two stored copies —
/// the file and a copy in the app's own preferences, whose binding is
/// declared and named in the record's file alone; lock 8 pins the slot's
/// two new uses of the record and the pane's case that reads its standing;
/// lock 6 counts the copy's one read of the app's own persistent domain;
/// and lock 11 is new —
///
/// 11. The record's code and its second copy's sites: the record's
///     mutations, its reading and its standing, the copy's store and the
///     file's write are pinned whole; the two stored copies are reached by
///     the record's reading, its Unpair write, its clear and its try again
///     alone; the try again is called from the slot, the controller (as the
///     menu or Settings opens, and as NapCat quits, right after the kill
///     switch) alone; and the copy's key is named at its declaration and in
///     the copy's store alone.
///
/// AMENDED (#339): lock 1's wiring line hands the slot the real live
/// marker, and the slot's item calls include the commit's read-back; lock 3
/// counts the marker's file and type among the pairing's; lock 4 keeps the
/// C1 tests off the real marker and its file; lock 8 pins the slot's three
/// bodies that remove or write the marker and every site of the not-live
/// reading; lock 9 pins the marker's real file and the real marker; lock 11
/// pins the slot's try again and the refresh's new line; and lock 12 is new —
///
/// 12. The pairing's live marker: its code is pinned whole; its medium is
///     reached at its pinned sites alone; its type is named at its
///     declaration, its real binding, the slot and the wiring alone; and
///     the slot names its marker at its pinned sites alone (its member, its
///     init, one reading, one write, three removals, one try again) and
///     behind no dot but its init's, its try again pinned whole.
///
/// AMENDED (#343): lock 11 pins the record's standing as following its
/// file's write alone, and the slot's standing whole: not saved only while
/// the Mac has accepted neither the removal of the live marker nor the
/// write of the record's file; locks 8 and 11 pin the slot's standing at its
/// new lines, and lock 12 lets the slot's standing alone read whether the
/// marker's removal is owed (no I/O).
///
/// AMENDED (#355, pairing v2): lock 1 pins the pairing v2 item (its real
/// store, its account, its data-protection line) and the one write that
/// takes the Mac key block and its self-test; lock 2 pins the nonce's v2
/// sites; lock 3 keeps the signer's types off the decision path; lock 4
/// keeps the tests off the real item and the enclave; lock 6 pins the
/// enclave seam in the init and the wiring, and the self-tests' nonces;
/// lock 7 counts the signer's three redactions; locks 8, 11 and 12 pin the
/// signer's read, the commit's self-test and the display-only check of the
/// earlier marker; and lock 13 is new —
///
/// 13. The Mac key block and the enclave: one file names the enclave, its
///     access control is pinned whole, and its live conformer is built by
///     the pairing wiring and the Replies wiring alone (AMENDED, #388,
///     deliberate; was: the pairing wiring); the block's type is a stored member of the
///     controller once and of nothing else outside the slot and the signer,
///     and none of the ceremony's values gains one; the controller holds it
///     at its pinned sites and hands it to the slot's one write at one site;
///     the signer alone reads the slot's block, through one read pinned
///     whole; the item's strict read opens with its length cap, ahead of
///     the split; and no app source names the earlier pairing's builders,
///     its payload reader or its domains.
struct PairingStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources

    static let ceremonyFile = "PairingCeremony.swift"
    static let controllerFile = "PairingController.swift"
    static let slotFile = "PairedKeyStore.swift"
    static let sheetFile = "PairingSheet.swift"
    /// #339: the pairing's live marker.
    static let markerSourceFile = "PairingLiveMarker.swift"
    /// AMENDED (#339): and the live marker's file.
    static let pairingFiles = [ceremonyFile, controllerFile, slotFile, sheetFile, markerSourceFile]

    static func text(_ name: String, in sources: Sources) -> String { ApprovalChannelStructureTests.text(name, in: sources) }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    /// `pattern`'s sites across `sources` must be exactly `allowed` (file →
    /// line → count), in every constructor scan copy (backticks removed,
    /// block comments a space).
    static func appSiteFailures(_ pattern: String, in sources: Sources, allowed: [String: [String: Int]], rule: String) -> [String] {
        var failures: [String] = []
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += ApprovalRecordPathStructureTests.siteFailures(pattern, in: copy, file: name,
                                                                          allowed: allowed[name] ?? [:], rule: rule)
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    // MARK: - 1. The comparison cannot be skipped

    /// The state machine's Codes Match, whole: the one place a commit is
    /// returned, while comparing, inside the window.
    static let codesMatchBody = "private mutating func codesMatch(now: TimeInterval) -> [PairingEffect] {"
        + " guard case .comparing(let candidate) = phase else { return [] }"
        + " guard now < deadline else { return end(.expired) }"
        + " phase = .committing(candidate) return [.commit(candidate)] }"

    /// AMENDED (#355, deliberate): the shell hands the slot's one write the
    /// phone and the ceremony's Mac key block, with the self-test it runs
    /// over the block as stored (`controllerCommitCase`, pinned whole in lock
    /// 13); the slot's one write takes the block and the self-test.
    /// AMENDED (#377, deliberate): the reply link's frames spell the token of
    /// the kind that carries a reply's text once, on its one line; the kind's
    /// Swift name is another word, so no other line of the frames holds it.
    static let commitSites: [String: [String: Int]] = [
        ceremonyFile: ["case commit(PairingCandidate)": 1, "return [.commit(candidate)]": 1],
        controllerFile: ["case .commit(let candidate):": 1, "return .committed(keys.commit(phone, block: block, selfTest: { kept in": 1],
        slotFile: [slotCommitHead: 1],
        framesFile: [framesTokenLine: 1],
    ]
    /// #377: the reply link's frames and their one line spelling the token.
    static let framesFile = "ReplyFrames.swift"
    static let framesTokenLine = "case .replyText: \"commit\""
    static let slotCommitHead = "func commit(_ phone: PairedPhone, block: MacKeyBlock, selfTest: (MacKeyBlock) -> Bool) -> Bool {"

    static let codesMatchSites: [String: [String: Int]] = [
        ceremonyFile: ["case codesMatch(now: TimeInterval)": 1, "case .codesMatch(let now): return codesMatch(now: now)": 2,
                       codesMatchHead: 1],
        controllerFile: ["func codesMatch() { run(.codesMatch(now: clock().timeIntervalSince1970)) }": 2],
        sheetFile: ["case cancel, theyDontMatch, codesMatch, done, startOver, close": 1,
                    "case .codesMatch: return \"Codes Match\"": 1,
                    "countdown: countdown, actions: [.theyDontMatch, .codesMatch], actionsEnabled: enabled)": 1,
                    "case .codesMatch: pairing.codesMatch()": 2],
    ]
    static let codesMatchHead = "private mutating func codesMatch(now: TimeInterval) -> [PairingEffect] {"

    /// The real item's binding and the real calls, spelled split so no test
    /// file names them (KeychainTopicStoreTests.noTestFileCanReachTheRealKeychain).
    /// AMENDED (#355, deliberate): the real item is the pairing v2 item; no
    /// store is built over the earlier pairing's item any more.
    static let realItem = "pairingV2" + "Keychain"
    static let realCalls = "security" + "Framework"
    /// AMENDED (#247): the slot is handed the real outstanding-Unpair record
    /// on the same line (`realRecord`, lock 9). AMENDED (#308): the app binds
    /// its one slot to a local on that line, still its one construction, and
    /// hands that one value to the pairing controller and the toggle.
    /// AMENDED (#316, deliberate): the real item reaches the slot through
    /// the read deadline, built on that same line over the real item, with
    /// the deadline's one constant (lock 10). AMENDED (#339): the slot is
    /// handed the real live marker on the same line (`realMarker`, lock 9).
    static let wiringLine = "let keys = PairedKeyStore(items: KeychainReadDeadline(KeychainTopicStore." + realItem
        + "), unpairs: UnpairRecord." + realRecord + ", liveMarker: PairingLiveMarker." + realMarker + ")"
    static let itemLine = "static let " + realItem + " = KeychainTopicStore(item: .pairingV2, calls: ." + realCalls + ")"

    /// The slot and its item: built by the app's wiring alone; written by
    /// its `commit` alone.
    static let slotSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bPairedKeyStore\s*(?:\.\s*init\s*)?\("#,
         ["NapCatApp.swift": [wiringLine: 1]],
         "the slot is built by the app's wiring only"),
        (#"\b"# + realItem + #"\b"#,
         ["KeychainTopicStore.swift": [itemLine: 1], "NapCatApp.swift": [wiringLine: 1]],
         "the real paired-key item is handed to the slot once, by the app's wiring"),
        // AMENDED (#355, deliberate): the pairing v2 item's name is used by
        // the keychain store alone — its real store, its label and its
        // data-protection configuration — and the earlier item's name by no
        // source at all (`scripts/uninstall.sh` removes that item by its
        // literals, parity-locked in KeychainTopicStoreTests).
        (#"\.\s*pairingV2\b"#,
         ["KeychainTopicStore.swift": [
            itemLine: 1, "var label: String { item == .pairingV2 ? Self.pairingV2ItemLabel : Self.itemLabel }": 1,
            "var usesDataProtection: Bool { item == .pairingV2 }": 1]],
         "the pairing item's name is used by the keychain store only"),
        (#"\.\s*pairedPhone\b"#, [:], "no store is built over the earlier pairing's item"),
        // AMENDED (#247): every call on the slot's item is pinned
        // (`slotItemCalls`): its reads, its one write (commit) and its one
        // deletion (the slot's removal).
        (#"\bitems\s*\.\s*(?:write|delete|read)\b"#,
         [slotFile: slotItemCalls],
         "the slot's item is read at its pinned sites, written (by commit) and deleted (by the slot's removal) at one site each"),
        // The C1 security review's R3: the item is the slot's alone (private,
        // `slotItemSites`), and no member access or key path anywhere names
        // it (M1 aliased it, M2 reached it by key path).
        (#"\.\s*items\b"#,
         [slotFile: ["self.items = items": 1]],
         "nothing reaches the slot's item through a member access or a key path"),
        // … and every name that leads to the real keychain sits on its
        // pinned lines (M3 built a second real handle from the account
        // literal and wrote it from another file): the paired item's account,
        // the item-name and store types (however a construction is spelled —
        // a typed `.init` or an unapplied one still names its type), the
        // real calls' binding and the topic store's.
        (NSRegularExpression.escapedPattern(for: pairedAccount),
         ["KeychainTopicStore.swift": [pairedNameLine: 1]],
         "the paired item's account is spelled once, in its name"),
        // AMENDED (#355): and the pairing v2 item's account, once, in its name.
        (NSRegularExpression.escapedPattern(for: pairingAccount),
         ["KeychainTopicStore.swift": [pairingNameLine: 1]],
         "the pairing item's account is spelled once, in its name"),
        (#"\bKeychainItemName\b"#,
         ["KeychainTopicStore.swift": ["struct KeychainItemName: Equatable, Sendable {": 1, topicNameLine: 1, pairedNameLine: 1,
                                       pairingNameLine: 1, "let item: KeychainItemName": 1]],
         "the keychain's item names are built at their two sites only"),
        (#"\bKeychainTopicStore\b"#,
         ["KeychainTopicStore.swift": ["struct KeychainTopicStore: TopicStore {": 1, topicStoreLine: 1, itemLine: 1,
                                       "extension KeychainTopicStore" + conformance: 1],
          "NapCatApp.swift": ["topicStore: KeychainTopicStore." + topicItem: 1, wiringLine: 1]],
         "the real keychain stores are built at their two sites and handed on by the app's wiring only"),
        (#"\b"# + realCalls + #"\b"#,
         ["KeychainTopicStore.swift": ["static let " + realCalls + " = KeychainItemCalls(": 1, topicStoreLine: 1, itemLine: 1]],
         "the real keychain calls are handed to the two real stores only"),
        (#"\b"# + topicItem + #"\b"#,
         ["KeychainTopicStore.swift": [topicStoreLine: 1], "NapCatApp.swift": ["topicStore: KeychainTopicStore." + topicItem: 1]],
         "the topic's real store is handed on by the app's wiring only"),
    ]

    /// The paired item's account, its name and the topic's real store, as
    /// written (the bindings split, as above).
    static let pairedAccount = "paired-iphone-key"
    static let topicItem = "login" + "Keychain"
    static let topicNameLine = "static let ntfyTopic = KeychainItemName(service: \"com.muratalkan.napcat\", account: \"ntfy-topic\")"
    static let pairedNameLine = "static let pairedPhone = KeychainItemName(service: \"com.muratalkan.napcat\", account: \"" + pairedAccount + "\")"
    /// #355: the pairing v2 item's account and name.
    static let pairingAccount = "paired-iphone-v2"
    static let pairingNameLine = "static let pairingV2 = KeychainItemName(service: \"com.muratalkan.napcat\", account: \"" + pairingAccount + "\")"
    static let topicStoreLine = "static let " + topicItem + " = KeychainTopicStore(item: .ntfyTopic, calls: ." + realCalls + ")"

    /// R3: every `items` in the slot's own file — the item is private (so
    /// the compiler keeps every other file off it), handed on once by the
    /// init, and used at its pinned sites (AMENDED, #247: `slotItemCalls`).
    static let slotItemSites: [String: [String: Int]] = [
        slotFile: slotItemCalls.merging(["private let items: any TopicStore": 1, slotInitLine: 1, "self.items = items": 2]) { $1 },
    ]
    /// The slot's init. AMENDED (#339): it takes the live marker too.
    static let slotInitLine = "init(items: any TopicStore, unpairs: UnpairRecord, liveMarker: PairingLiveMarker) {"
    /// #247: every call on the slot's item — its reads, its one write and
    /// its one deletion. AMENDED (#339): and the commit's read-back of the
    /// key it wrote. AMENDED (#355, deliberate): the signer's read reads the
    /// item once, as `read()` does (pinned whole in lock 13), and the one
    /// write writes the item text built with the block.
    static let slotItemCalls: [String: Int] = [
        "let held = items.read()": 2, "unpairs.record(items.read())": 1, "guard unpairs.holds(items.read()) else {": 1,
        "guard let text = Self.text(of: phone, block: block), items.write(text) else { return false }": 1,
        "guard items.delete() else { return false }": 1, "let stored = items.read()": 1]

    static func compareFailures(_ sources: Sources) -> [String] {
        let ceremony = text(ceremonyFile, in: sources)
        guard ceremony.contains("struct PairingCeremonyState"), !text(controllerFile, in: sources).isEmpty,
              !text(slotFile, in: sources).isEmpty, !text(sheetFile, in: sources).isEmpty else {
            return ["a pairing file is missing — the compare lock would be vacuous"]
        }
        var failures: [String] = []
        let flat = MenuPanelStructureTests.flat(ceremony)
        if ApprovalChannelStructureTests.count(codesMatchBody, in: flat) != 1 {
            failures.append("Codes Match must return the commit, while comparing, inside the window — exactly as pinned")
        }
        if ApprovalChannelStructureTests.count("phase = .committing(", in: ceremony) != 1 {
            failures.append("only Codes Match moves the ceremony to committing")
        }
        failures += appSiteFailures(#"\bcommit\b"#, in: sources, allowed: commitSites,
                                    rule: "the slot's commit is reached from Codes Match alone")
        failures += appSiteFailures(#"\bcodesMatch\b"#, in: sources, allowed: codesMatchSites,
                                    rule: "Codes Match is the sheet's button's alone")
        for (pattern, allowed, rule) in slotSites {
            failures += appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        failures += appSiteFailures(#"\bitems\b"#, in: sources.filter { $0.name == slotFile }, allowed: slotItemSites,
                                    rule: "the slot's item is private to it, handed on once and used at its pinned sites")
        // S-PAIR-C1.5 (the C1 security delta check's (d)): inside the keychain store every use of its
        // calls is pinned, and the item's account is set at one place, from
        // its name — no hand-built query reaches the paired item.
        failures += appSiteFailures(#"\bcalls\b"#, in: sources.filter { $0.name == storeFile }, allowed: [storeFile: callsSites],
                                    rule: "the store's four keychain calls are made at their four sites, on its own query")
        failures += appSiteFailures(#"\bkSecAttrAccount\b"#, in: sources, allowed: [storeFile: [accountLine: 1]],
                                    rule: "an item's account is set at one place, in the store's base query, from its name")
        // The C1.5 security review's R4: every keychain attribute and value the store names.
        failures += appSiteFailures(#"\bkSec\w+"#, in: sources.filter { $0.name == storeFile }, allowed: [storeFile: keychainConstantSites],
                                    rule: "the store names keychain attributes in its three queries and its one update alone")
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    static let storeFile = "KeychainTopicStore.swift"
    static let accountLine = "kSecAttrAccount as String: item.account,"
    /// The C1.5 security review's R4 (its N-34d: `let put = <the add call>` and a
    /// hand-built query, in the store's own file, passed every lock): every
    /// line of the store naming a `kSec…` attribute or value — its base,
    /// read and add queries and its one update — so a query built anywhere
    /// else in its file is off the list. Chosen over banning the attributes'
    /// raw strings (`"acct"`, `"svce"`, `"v_Data"`): a ban on string literals
    /// is a deny-list that splitting defeats (RP4' itself split the account),
    /// and a dictionary of raw keys does nothing until a keychain call takes
    /// it — every call is pinned: each item call named once, as a word, at
    /// its binding (KeychainTopicStoreTests, R4's other half), and the store's
    /// `calls` at their four sites (above). A raw key slipped into the item's
    /// own queries is caught by value: the query tests pin each query's exact
    /// size and the absent sync, data-protection and access-group keys
    /// (`theQueriesAddressOneNonSynchronizableGenericPasswordItem`).
    static let keychainConstantSites = ["kSecClass as String: kSecClassGenericPassword,": 2, "kSecAttrService as String: item.service,": 1,
                                        accountLine: 1, "kSecReturnData as String: true,": 1, "kSecMatchLimit as String: kSecMatchLimitOne,": 2,
                                        "kSecValueData as String: data,": 1, "kSecAttrLabel as String: label,": 1,
                                        accessibleLine: 3, dataProtectionLine: 1,
                                        "let updated = calls.update(baseQuery, [kSecValueData as String: data])": 1]
    /// AMENDED (#355, deliberate): the item's class of availability is
    /// this-device-only after the first unlock for the pairing v2 item and
    /// unchanged for the topic's; and the base query asks for the
    /// data-protection keychain for the pairing v2 item alone (every call on
    /// it starts there).
    static let accessibleLine = "kSecAttrAccessible as String: usesDataProtection ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"
        + " : kSecAttrAccessibleAfterFirstUnlock,"
    static let dataProtectionLine = "if usesDataProtection { query[kSecUseDataProtectionKeychain as String] = true }"
    /// Every `calls` in the store's file: its stored calls, the two real
    /// stores handed the real ones, and its four uses.
    static let callsSites = ["let calls: KeychainItemCalls": 1, topicStoreLine: 1, itemLine: 1,
                             "let answer = calls.copyData(readQuery)": 1,
                             "let updated = calls.update(baseQuery, [kSecValueData as String: data])": 1,
                             "let added = calls.add(addAttributes(data))": 1, "let status = calls.delete(baseQuery)": 1]

    @Test func theComparisonCannotBeSkipped() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.compareFailures(sources).isEmpty, "\(Self.compareFailures(sources))")
        let ceremony = Self.ceremonyFile
        let verified = "                phase = .comparing(candidate)\n                return [.audit(.verified)]"
        #expect(Self.text(ceremony, in: sources).contains(verified), "vacuity: the freeze is where the canaries plant")
        let mutants: [(String, Sources)] = [
            ("committed on the verified fetch (no Codes Match)", Self.mutate(sources, ceremony) {
                $0.replacingOccurrences(of: verified, with: "                phase = .committing(candidate)\n"
                                        + "                return [.audit(.verified), .commit(candidate)]") }),
            ("Codes Match outside the window", Self.mutate(sources, ceremony) {
                $0.replacingOccurrences(of: "        guard now < deadline else { return end(.expired) }\n        phase = .committing(",
                                        with: "        phase = .committing(") }),
            ("Codes Match from any phase", Self.mutate(sources, ceremony) {
                $0.replacingOccurrences(of: "        guard case .comparing(let candidate) = phase else { return [] }\n        guard now",
                                        with: "        guard let candidate = frozen else { return [] }\n        guard now") }),
            ("They Don't Match commits", Self.mutate(sources, ceremony) {
                $0.replacingOccurrences(of: "        guard case .comparing = phase else { return [] }\n        return end(.stoppedMismatch)",
                                        with: "        guard case .comparing(let c) = phase else { return [] }\n        return [.commit(c)]") }),
            ("the shell writes the slot on its own", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nextension PairingController { func zz(_ p: PairedPhone, _ k: PairedKeyStore) { _ = k.commit(p) } }" }),
            ("an unapplied commit", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = PairedKeyStore.commit" }),
            ("a second slot built", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet zz = PairedKeyStore(items: FakeItems())" }),
            ("the real item written directly", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = KeychainTopicStore." + Self.realItem + ".write(\"x\")" }),
            ("the item named elsewhere", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet zz = KeychainTopicStore(item: .pairedPhone, calls: c)" }),
            ("a second write of the slot's item", Self.mutate(sources, Self.slotFile) {
                $0 + "\nextension PairedKeyStore { func zz() -> Bool { items.write(\"\") } }" }),
            ("Codes Match pressed by the timer", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "    func tick() { run(.tick(now: clock().timeIntervalSince1970)) }",
                                        with: "    func tick() { run(.tick(now: clock().timeIntervalSince1970)); codesMatch() }") }),
            ("Codes Match on another button", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "case .startOver: pairing.begin()", with: "case .startOver: pairing.codesMatch()") }),
            ("a backticked commit", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = k.`commit`(p)" }),
        ]
        // The C1 security review's R3: its M1-M3, as planted, and their
        // neighbours — the item made visible, aliased in its own file, and a
        // second real store however it is built or wherever its real calls
        // come from.
        let store = "KeychainTopicStore.swift"
        let insideStore = "    static let itemLabel = \"NapCat ntfy topic\"\n"
        let r3: [(String, Sources)] = [
            ("M1: the slot's item aliased and written", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nextension PairingController { func zz(_ p: PairedPhone) -> Bool { let slot = keys.items; "
                    + "return slot.write(PairedKeyStore.text(of: p)) } }" }),
            ("M2: the slot's item reached by key path", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nextension PairingController { func zz2(_ p: PairedPhone) -> Bool { "
                    + "keys[keyPath: \\.items].write(PairedKeyStore.text(of: p)) } }" }),
            ("M3: a second real handle by the account literal, written from another file", Self.mutate(Self.mutate(sources, store) {
                $0 + "\nextension KeychainTopicStore { static let zzSlot = KeychainTopicStore(item: KeychainItemName(service: "
                    + "\"com.muratalkan.napcat\", account: \"" + Self.pairedAccount + "\"), calls: ." + Self.realCalls + ") }" },
                "MenuContentView.swift") { $0 + "\nfunc zzWrite(_ p: PairedPhone) -> Bool { KeychainTopicStore.zzSlot.write(PairedKeyStore.text(of: p)) }" }),
            ("the slot's item made visible", Self.mutate(sources, Self.slotFile) {
                $0.replacingOccurrences(of: "    private let items: any TopicStore\n", with: "    let items: any TopicStore\n") }),
            ("the slot's item aliased in its own file", Self.mutate(sources, Self.slotFile) {
                $0 + "\nextension PairedKeyStore { var spare: any TopicStore { items } }" }),
            ("a key path to the slot's item, by its type", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = \\PairedKeyStore.items" }),
            ("a second real store, init-spelled", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = KeychainTopicStore.init(item: n, calls: c)" }),
            ("a second real store by typed implicit init", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz: KeychainTopicStore = .init(item: n, calls: c)" }),
            ("a backticked second store", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = `KeychainTopicStore`(item: n, calls: c)" }),
            ("the account split, the name built beside the others", Self.mutate(sources, store) {
                $0 + "\nextension KeychainItemName { static let zz = KeychainItemName(service: s, account: \"paired-\" + \"iphone-key\") }" }),
            ("the account literal elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = \"" + Self.pairedAccount + "\"" }),
            ("a third store in the store's own body, on the real calls", Self.mutate(sources, store) {
                $0.replacingOccurrences(of: insideStore, with: "    static let zz = Self(item: .init(service: s, account: a), calls: ."
                                        + Self.realCalls + ")\n" + insideStore) }),
            ("a third store in the store's own body, on the topic store's calls", Self.mutate(sources, store) {
                $0.replacingOccurrences(of: insideStore, with: "    static let zz = Self(item: .init(service: s, account: a), calls: "
                                        + Self.topicItem + ".calls)\n" + insideStore) }),
            // The C1 security delta check's (d): a hand-built query written through the store's own
            // calls, inside its file; an account set anywhere else.
            ("a hand-built paired-key write through the store's calls", Self.mutate(sources, store) {
                $0 + "\nextension KeychainTopicStore {\n    func zz(_ d: Data) -> OSStatus {\n"
                    + "        calls.add([kSecClass as String: kSecClassGenericPassword, kSecValueData as String: d])\n    }\n}" }),
            ("the calls kept aside", Self.mutate(sources, store) {
                $0 + "\nextension KeychainTopicStore { var zz: KeychainItemCalls { calls } }" }),
            ("an account set elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz: [String: Any] = [kSecAttrAccount as String: \"x\"]" }),
            ("a second account in the store's query", Self.mutate(sources, store) {
                $0.replacingOccurrences(of: Self.accountLine, with: Self.accountLine + "\n            kSecAttrAccount as String: \"x\",") }),
        ]
        // The C1.5 security review's R4: its RP4', as planted (a keychain write
        // from a new site in the store's file — the call unapplied, the
        // account by its raw key, the literal split), and a query built aside
        // or widened in place. (The item-call half of R4 is
        // KeychainTopicStoreTests'; the call is spelled split here too.)
        let add = "Sec" + "Item" + "Add"
        let r4: [(String, Sources)] = [
            ("RP4': a keychain write from a new site in the store's file", Self.mutate(sources, store) {
                $0 + "\nfunc zzSecRevPlant(_ data: Data) -> OSStatus {\n    let put = " + add + "\n"
                    + "    return put([kSecClass as String: kSecClassGenericPassword, \"svce\": \"com.muratalkan.napcat\",\n"
                    + "                \"acct\": \"paired-\" + \"iphone-key\", \"v_Data\": data] as CFDictionary, nil)\n}\n" }),
            ("a query built aside in the store's file", Self.mutate(sources, store) {
                $0 + "\nextension KeychainItemName { static let zzQuery: [String: Any] = [kSecClass as String: kSecClassGenericPassword] }" }),
            ("an attribute added to the item's queries", Self.mutate(sources, store) {
                $0.replacingOccurrences(of: Self.accountLine, with: Self.accountLine + "\n            kSecAttrIsInvisible as String: true,") }),
            ("the read asks for every match", Self.mutate(sources, store) {
                $0.replacingOccurrences(of: "kSecMatchLimit as String: kSecMatchLimitOne,", with: "kSecMatchLimit as String: kSecMatchLimitAll,") }),
        ]
        for (name, mutant) in mutants + r3 + r4 {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.compareFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // R4: in lock 1 it is the kSec pin that catches RP4' (its account is
        // a raw key, split, and it makes its own call: nothing else here sees it).
        let rp4Failures = Self.compareFailures(r4[0].1)
        #expect(!rp4Failures.isEmpty && rp4Failures.allSatisfy { $0.contains(#"'\bkSec\w+'"#) }, "\(rp4Failures)")
        // R4 over-match controls, in the store's own file: a word that only
        // contains the prefix, and a whole-line comment naming an attribute.
        #expect(Self.compareFailures(Self.mutate(sources, store) {
            $0 + "\nlet zzkSecond = 1, isKSec = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never kSecAttrSynchronizable, never kSecClass outside a query")
        }).isEmpty)
        // Over-match controls: names that only contain the pinned words, and
        // a whole-line comment naming them.
        #expect(Self.compareFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet committed = 1, commitCount = 2, codesMatched = 3"
                + "\nlet itemsCount = 4, lineItems = [5], KeychainTopicStores = 6, KeychainItemNames = 7"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never keys.commit(p) outside Codes Match")
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never keys.items, never \\.items, never KeychainTopicStore(item:calls:)"
                                                                  + "\n/// never KeychainItemName(service:account:) for \"" + Self.pairedAccount + "\"")
        }).isEmpty)
    }

    // MARK: - 2. The nonce stays on the screen

    /// AMENDED (#355, deliberate): pairing v2's builders take the nonce
    /// with the ceremony's Mac key (the begin event, the payload, the checks,
    /// the record name); the state answers whether a value is its nonce (the
    /// shell's self-test nonce must never be); and the shell hands the nonce
    /// to the Mac key's making only to keep the self-test's nonce from it.
    static let nonceSites: [String: [String: Int]] = [
        ceremonyFile: [
            "case begin(nonce: [UInt8], macKey: [UInt8], rotating: Bool, now: TimeInterval)": 1,
            "private var nonce: [UInt8]?": 1,
            "var holdsNonce: Bool { nonce != nil }": 1,
            "func isNonce(_ bytes: [UInt8]) -> Bool { nonce == bytes }": 1,
            "guard case .showing = phase, visible, let nonce, let macKey else { return nil }": 1,
            "return PairingV2.payload(nonce: nonce, macKey: macKey)": 2,
            "case let .begin(nonce, macKey, rotating, now): return begin(nonce: nonce, macKey: macKey, rotating: rotating, now: now)": 3,
            "private mutating func begin(nonce: [UInt8], macKey: [UInt8], rotating: Bool, now: TimeInterval) -> [PairingEffect] {": 1,
            "guard PairingV2.payload(nonce: nonce, macKey: macKey) != nil, let name = PairingResponseCheck.recordName(nonce: nonce) else {": 4,
            "self.nonce = nonce": 2,
            "guard let nonce, let macKey else { return refuse(.confirmationInvalid) }": 1,
            "switch PairingResponseCheck.check(response, nonce: nonce, macKey: macKey) {": 2,
            "nonce = nil": 1,
            "static func check(_ response: PairingResponseClaim, nonce: [UInt8], macKey: [UInt8]) -> Outcome {": 1,
            "guard nonce.count == ApprovalSigning.pairingNonceByteCount,": 1,
            "using: SymmetricKey(data: nonce)) else {": 1,
            "guard let proofMessage = PairingV2.proofMessage(nonce: nonce, phoneKey: response.publicKey, macKey: macKey),": 2,
            "static func recordName(nonce: [UInt8]) -> String? {": 1,
            "PairingV2.recordNameInput(nonce: nonce)": 2,
        ],
        controllerFile: [
            "guard let nonce = makeNonce() else {": 1,
            "guard let block = makeMacKey(avoiding: nonce) else { return }": 1,
            "run(.begin(nonce: nonce, macKey: block.macKey, rotating: rotating, now: clock().timeIntervalSince1970))": 2,
            "private func makeMacKey(avoiding nonce: [UInt8]) -> MacKeyBlock? {": 1,
            "guard let testNonce = Self.secureNonce(), testNonce != nonce,": 1,
            // The self-test's own nonce, by its label, at Begin and at the commit.
            "MacSigner.selfTest(block, nonce: testNonce, enclave: enclave) else { return refuseMacKey(.macKeySelfTestFailed) }": 1,
            "return MacSigner.selfTest(kept, nonce: testNonce, enclave: enclave)": 1,
        ],
    ]

    /// The payload, and what could carry it out of the sheet.
    static let payloadSites: [String: [String: Int]] = [
        ceremonyFile: ["var qrPayload: String? {": 1],
        sheetFile: ["let qrPayload: String?": 1, "qrPayload: nil, fingerprint: nil, status: endedLine(.expired), notes: [], countdown: nil,": 1,
                    "qrPayload: nil, fingerprint: nil, status: PanelLine(text: hiddenLine, severity: .info),": 1,
                    "guard let payload = state.qrPayload else {": 1,
                    "qrPayload: payload, fingerprint: nil, status: status, notes: [privacyNote],": 1,
                    "qrPayload: nil, fingerprint: candidate.fingerprint,": 1,
                    "return PairingSheetContent(screen: .paired, title: title(.paired, rotating: false), subtitle: nil, qrPayload: nil,": 1,
                    "qrPayload: nil, fingerprint: nil, status: endedLine(end), notes: [], countdown: nil,": 1,
                    "if let payload = content.qrPayload {": 1],
    ]

    /// The C1 security review's R5: every line of the sheet naming the drawn
    /// `payload` — handed from the content to the QR view, and from the view
    /// to CoreImage's generator, nowhere else (M8 made it the QR's
    /// accessibility value) — and the sheet's one `Image`, the QR, labelled
    /// in fixed words (M7 labelled it with the payload).
    static let sheetPayloadSites: [String: [String: Int]] = [
        sheetFile: ["guard let payload = state.qrPayload else {": 1,
                    "qrPayload: payload, fingerprint: nil, status: status, notes: [privacyNote],": 1,
                    "if let payload = content.qrPayload {": 1, "QRCodeView(payload: payload)": 2, "let payload: String": 1,
                    "if let modules = Self.image(payload),": 1, "static func image(_ payload: String) -> CGImage? {": 1,
                    "filter.message = Data(payload.utf8)": 1],
    ]
    static let qrImageLine = "Image(drawn, scale: CGFloat(Self.wholeScale(displayScale)), label: Text(PairingSheetContent.qrAccessibilityLabel))"

    /// Matched as words (`fingerprint(` is no `print(`).
    static let leakTokens = [#"\bNSPasteboard\b"#, #"\bUIPasteboard\b"#, #"\.help\("#, #"\bprint\("#, #"\bNSLog\b"#,
                             #"\bos_log\b"#, #"\bdebugPrint\b"#, #"\bdump\("#, #"\.contextMenu\b"#, #"\bUserDefaults\b"#,
                             #"@AppStorage\b"#, #"\bFileManager\b"#, #"\bwrite\(to\b"#]

    static func nonceFailures(_ sources: Sources) -> [String] {
        var failures = appSiteFailures(#"\bnonce\b"#, in: sources.filter { [ceremonyFile, controllerFile].contains($0.name) },
                                       allowed: nonceSites, rule: "the nonce goes only to the wire's builders and the checks")
        failures += appSiteFailures(#"\bqrPayload\b"#, in: sources, allowed: payloadSites,
                                    rule: "the payload is drawn by the QR view and named nowhere else")
        let sheet = sources.filter { $0.name == sheetFile }
        failures += appSiteFailures(#"\bpayload\b"#, in: sheet, allowed: sheetPayloadSites,
                                    rule: "the sheet hands the payload to the QR's generator and nothing else")
        failures += appSiteFailures(#"\bImage\b"#, in: sheet, allowed: [sheetFile: [qrImageLine: 1]],
                                    rule: "the sheet's one image is the QR, labelled in fixed words")
        for (name, text) in sources where [ceremonyFile, sheetFile].contains(name) {
            for token in leakTokens + [#"\bLogger\b"#, #"\blogger\b"#] where ApprovalRecordPathStructureTests.hits(token, in: text) {
                failures.append("'\(token)' in \(name) — nothing of the code is logged, kept, copied or shown twice")
            }
        }
        for token in leakTokens where ApprovalRecordPathStructureTests.hits(token, in: text(controllerFile, in: sources)
            .replacingOccurrences(of: "defaults: UserDefaults) -> PairingController? {", with: "")) {
            failures.append("'\(token)' in \(controllerFile) — only the record's name is remembered")
        }
        let controller = text(controllerFile, in: sources)
        // AMENDED (S-PAIR-C1.5, #170): and a remembered name of any other
        // shape than a pairing record's is forgotten, unused.
        let remembered = ApprovalRecordPathStructureTests.siteTally(#"\bwriteRemembered\s*\("#, in: controller)
        if remembered != ["writeRemembered(name)": 1, "if gone, readRemembered() == name { writeRemembered(nil) }": 1,
                          "if await source.delete(recordName: name), readRemembered() == name { writeRemembered(nil) }": 1,
                          "writeRemembered(nil)": 1] {
            failures.append("only the record's NAME is remembered, and forgotten once the record is gone: \(remembered)")
        }
        let logged = ApprovalRecordPathStructureTests.siteTally(#"\blogger\s*\."#, in: controller)
        if logged != ["logger.notice(\"\\(event.code, privacy: .public)\")": 1] {
            failures.append("the pairing log writes closed codes only: \(logged)")
        }
        if ApprovalRecordPathStructureTests.hits(#"(?m)^    (?:\w+ |\w+\(\w+\) )*(?:var|let) \w*[Nn]once\b(?!:\s*\(\))"#,
                                                 in: controller) {
            failures.append("the shell keeps a nonce — it lives in the state machine alone")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theNonceStaysOnTheScreen() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.nonceFailures(sources).isEmpty, "\(Self.nonceFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the nonce remembered", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "            writeRemembered(name)\n", with: "            writeRemembered(name)\n"
                                        + "            writeRemembered(state.nonceText)\n") }),
            ("the shell keeps the nonce", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "    private var generation = 0\n", with: "    private var generation = 0\n"
                                        + "    private var lastNonce: [UInt8]?\n") }),
            ("the nonce handed elsewhere", Self.mutate(sources, Self.ceremonyFile) {
                $0.replacingOccurrences(of: "        self.nonce = nonce\n", with: "        self.nonce = nonce\n        Spare.seen = nonce\n") }),
            ("the payload logged", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nextension PairingController { func zz() { PairingLog.logger.notice(\"\\(self.state.qrPayload ?? \"\")\") } }" }),
            ("the payload copied", Self.mutate(sources, Self.sheetFile) {
                $0 + "\nfunc zz(_ p: String) { NSPasteboard.general.setString(p, forType: .string) }" }),
            ("the payload as a tooltip", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "                QRCodeView(payload: payload)\n",
                                        with: "                QRCodeView(payload: payload)\n                    .help(payload)\n") }),
            ("the payload spoken", Self.mutate(sources, Self.sheetFile) {
                $0 + "\nlet zz = PairingSheetContent.make(s, now: 0).qrPayload ?? \"\"" }),
            ("the payload elsewhere", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = pairing?.state.qrPayload" }),
            // The C1 security review's R5: its M7 and M8, as planted, and
            // their neighbours.
            ("M7: the QR's accessibility label is the payload", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "label: Text(PairingSheetContent.qrAccessibilityLabel)", with: "label: Text(payload)") }),
            ("M8: the QR's accessibility value is the payload", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "                QRCodeView(payload: payload)\n",
                                        with: "                QRCodeView(payload: payload)\n                    .accessibilityValue(payload)\n") }),
            ("the payload as the QR's hint", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: Self.qrImageLine, with: Self.qrImageLine + "\n                .accessibilityHint(Text(verbatim: payload))") }),
            ("the payload under the QR view's own label", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "                    .frame(maxWidth: .infinity)\n            }\n            if let fingerprint",
                                        with: "                    .frame(maxWidth: .infinity)\n                    .accessibilityLabel(Text(verbatim: payload))\n"
                                            + "            }\n            if let fingerprint") }),
            ("a second image labelled with the payload", Self.mutate(sources, Self.sheetFile) {
                $0 + "\nstruct ZZ: View { let code: String; var body: some View { Image(systemName: \"qrcode\").accessibilityLabel(code) } }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.nonceFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: words that only contain the pinned ones, and
        // a whole-line comment naming the shapes.
        #expect(Self.nonceFailures(Self.mutate(sources, Self.sheetFile) {
            $0 + "\nlet payloads = 1, payloadCount = 2, cgImageCount = 3, ImageCache = 4"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never Image(drawn, label: Text(payload)), never .accessibilityValue(payload)")
        }).isEmpty)
    }

    // MARK: - 3. Pairing arms nothing; the slot is read by the arming check and the verifier alone

    /// AMENDED for S-PAIR-C2 (#181), deliberately: `PairedPhoneRead` joined
    /// the list — `\bPairedPhone\b` does not match it, so a verifier handed a
    /// slot's reading (a C1 security review probe's shape) named no pinned
    /// type.
    /// AMENDED (#339): and the live marker.
    /// AMENDED (#355): and the signer's: the decision path names no Mac
    /// key block, no signer read and no signer.
    static let pairingTypes = ["PairedKeyStore", "PairedPhone", "PairedPhoneRead", "PairingController", "PairingCeremonyState",
                               "PairingCandidate", "PairingLiveMarker", "MacSigner", "MacKeyBlock", "MacKeyRead", "MacEnclave"]
    /// The approval files, the verifier and (the extraction of
    /// `PairedSignature`) the paired-key check it calls. AMENDED (#355): the
    /// signer's types above hold for all of them, the paired-key check too:
    /// the slot's block is read by the signer alone (lock 13), never on the
    /// decision path.
    static let unwiredFiles = ApprovalRecordPathStructureTests.approvalFiles
        + [ApprovalRecordPathStructureTests.verifierFile, ApprovalRecordPathStructureTests.signatureFile]
    static let armingTokens = ApprovalRecordPathStructureTests.verdictAPITokens
        + ApprovalRecordPathStructureTests.verifierTypes + ["ApprovalDecision", "signatureVerified"]

    /// AMENDED for S-PAIR-C2 (#181), deliberately: the slot reaches the
    /// decision path, as the slot itself and no reading of it — the
    /// verifier's one entry takes it (and reads it there,
    /// `ApprovalRecordPathStructureTests` lock 9f), and the intake hands it
    /// on. No approval file or the verifier names a pairing type anywhere
    /// else: none keeps a slot, a paired phone or a reading of one.
    /// AMENDED (#308, deliberate): the toggle's three factories take the
    /// app's one slot as a parameter (`makeIfEnabled`, `failDarkHost`,
    /// `approvalsHost`) and hand it on, to the wiring's one decision call:
    /// the toggle keeps no slot, reading or key, and reads none
    /// (`toggleKeySites`). AMENDED (#316, deliberate): the toggle READS the
    /// slot at exactly one site, the arming check, which takes it as its
    /// fourth parameter (one line more naming the slot's type), reads it on
    /// one line, `.paired` alone, and is handed it on the fail-dark
    /// factory's one call of the check; it still keeps no slot, reading or
    /// key, and a read anywhere else in the toggle still fails.
    static let armingCheckSlotParameter = "keys: PairedKeyStore) -> @Sendable () -> Bool {"
    static let armingCheckSlotRead = "guard case .paired = keys.read() else { return false }"
    static let armingCheckSlotCall =
        "approvalsHost(socketPath: socketPath, armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),"
    /// AMENDED (the extraction of `PairedSignature`, deliberate): the slot's
    /// readers, by name, are the arming check and the paired-key check. The
    /// verifier's entry still takes the slot, and hands it to the paired-key
    /// check, which takes it at its entry, reads it on one line and holds
    /// the paired phone for that one check: the pairing types on those three
    /// lines alone, so it keeps no slot, reading or phone either. AMENDED
    /// (#355): off the decision path, the signer reads the slot's block
    /// through the slot's one signer-only read (`macKeyRead`, pinned whole
    /// in lock 13); no file this lock reads names the signer's types, the
    /// paired-key check among them.
    static let signatureSlotSites: [String: Int] = [
        "static func paired(_ keys: PairedKeyStore) -> Paired? {": 1, "let phone: PairedPhone": 1,
        "let phone: PairedPhone? = switch keys.read() {": 1]
    static let wiredSlotSites: [String: [String: Int]] = [
        ApprovalRecordPathStructureTests.verifierFile: [
            "static func verify(_ evidence: DecisionEvidence, copy: ForwardedCopy?, keys: PairedKeyStore,": 1],
        ApprovalRecordPathStructureTests.signatureFile: signatureSlotSites,
        ApprovalChannelStructureTests.intakeFile: [
            "func receiveDecision(_ evidence: DecisionEvidence, copy: ForwardedCopy?, keys: PairedKeyStore,": 1],
        ApprovalChannelStructureTests.toggleFile: ["keys: PairedKeyStore,": 3, armingCheckSlotParameter: 1],
    ]
    /// #308: every `keys` in the toggle: its three parameters, the two
    /// hand-ons and the one decision call. AMENDED (#316): and the arming
    /// check's parameter, its one read and the one call that hands it on.
    /// AMENDED (#326): the decision call's line also hands the entry
    /// the gate, for its read after the verifier.
    static let toggleKeySites: [String: [String: Int]] = [
        ApprovalChannelStructureTests.toggleFile: [
            "keys: PairedKeyStore,": 3, "keys: keys,": 2, "keys: keys, toggleOn: toggleOn,": 2,
            "intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: toggleOn)": 2,
            armingCheckSlotParameter: 1, armingCheckSlotRead: 1, armingCheckSlotCall: 2],
    ]

    static func unwiredFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, text) in sources where pairingFiles.contains(name) {
            for token in armingTokens where text.contains(token) && !(name == controllerFile && token == "RemoteApprovalsController") {
                failures.append("'\(token)' in \(name) — pairing names nothing of the verdict API (the toggle only for its kill switch)")
            }
        }
        let typePattern = #"\b(?:"# + pairingTypes.joined(separator: "|") + #")\b"#
        failures += appSiteFailures(typePattern, in: sources.filter { unwiredFiles.contains($0.name) }, allowed: wiredSlotSites,
                                    rule: "the slot reaches the decision path as itself, at the verifier's one entry, handed on by "
                                        + "the intake (S-PAIR-C2) and by the toggle's wiring (#308)")
        failures += appSiteFailures(#"\bkeys\b"#, in: sources.filter { $0.name == ApprovalChannelStructureTests.toggleFile },
                                    allowed: toggleKeySites,
                                    rule: "the toggle hands the app's one slot on, keeps none, and reads it in the arming check alone")
        let controller = text(controllerFile, in: sources)
        if ApprovalChannelStructureTests.count("RemoteApprovalsController", in: controller) != 1
            || !controller.contains(Self.killSwitchLine) {
            failures.append("the pairing reaches the toggle once: Unpair's kill switch (setEnabled(false))")
        }
        return failures
    }

    @Test func theSlotIsReadByTheArmingCheckAndTheVerifierAlone() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.unwiredFailures(sources).isEmpty, "\(Self.unwiredFailures(sources))")
        let verifier: String = ApprovalRecordPathStructureTests.verifierFile
        let head: String = "enum DecisionVerifier {\n"
        #expect(Self.text(verifier, in: sources).contains(head), "vacuity: the verifier's body is where the in-body canary plants")
        let checkRead: String = "            " + Self.armingCheckSlotRead + "\n"
        #expect(ApprovalChannelStructureTests.count(checkRead, in: Self.text(ApprovalChannelStructureTests.toggleFile, in: sources)) == 1,
                "vacuity: the arming check's read is in the toggle once")
        let signature: String = ApprovalRecordPathStructureTests.signatureFile
        let signatureHead: String = "enum PairedSignature {\n"
        #expect(Self.text(signature, in: sources).contains(signatureHead), "vacuity: the paired-key check's body is where its canaries plant")
        let mutants: [(String, Sources)] = [
            // The extraction of `PairedSignature`: the paired-key check keeps
            // nothing of the slot between calls.
            ("the paired-key check keeps a slot", Self.mutate(sources, signature) {
                $0.replacingOccurrences(of: signatureHead, with: signatureHead + "    nonisolated(unsafe) static var zzKeys: PairedKeyStore?\n") }),
            ("the paired-key check keeps a reading", Self.mutate(sources, signature) {
                $0.replacingOccurrences(of: signatureHead, with: signatureHead + "    nonisolated(unsafe) static var zzRead: PairedPhoneRead?\n") }),
            ("the paired-key check keeps a paired phone", Self.mutate(sources, signature) {
                $0.replacingOccurrences(of: signatureHead, with: signatureHead + "    nonisolated(unsafe) static var zzPhone: PairedPhone?\n") }),
            ("the paired-key check handed a reading", Self.mutate(sources, signature) {
                $0.replacingOccurrences(of: "static func paired(_ keys: PairedKeyStore) -> Paired? {",
                                        with: "static func paired(_ keys: PairedKeyStore, _ zz: PairedPhoneRead) -> Paired? {") }),
            // #355: nor does it name the signer's types.
            ("the paired-key check reads the signer's block", Self.mutate(sources, signature) {
                $0.replacingOccurrences(of: signatureHead, with: signatureHead
                    + "    static func zz(_ keys: PairedKeyStore) -> MacKeyRead { keys.macKeyRead() }\n") }),
            ("the verifier keeps a slot", Self.mutate(sources, verifier) { $0 + "\nenum ZZ { static var keys: PairedKeyStore? }" }),
            ("the intake reads the slot", Self.mutate(sources, ApprovalChannelStructureTests.intakeFile) {
                $0 + "\nlet zz: PairedPhone? = nil" }),
            // A C1 security review probe, as planted, and in the verifier's body.
            ("the verifier reads the slot through PairedPhoneRead, as the probe planted it", Self.mutate(sources, verifier) {
                $0 + "\nextension DecisionVerifier { static func zz(_ r: PairedPhoneRead) -> [UInt8]? { "
                    + "if case .paired(let p) = r { return p.publicKey }; return nil } }" }),
            ("the same read in the verifier's body", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: head, with: head + "    static func zz(_ r: PairedPhoneRead) -> [UInt8]? { "
                    + "if case .paired(let p) = r { return p.publicKey }; return nil }\n") }),
            ("the intake keeps a reading", Self.mutate(sources, ApprovalChannelStructureTests.intakeFile) {
                $0 + "\nextension ApprovalIntake { static let zzRead = PairedPhoneRead.notPaired }" }),
            ("the host keeps the slot", Self.mutate(sources, ApprovalChannelStructureTests.hostFile) {
                $0 + "\nlet zzKeys: PairedKeyStore? = nil" }),
            ("the toggle keeps a paired phone", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nlet zzPhone: `PairedPhone`? = nil" }),
            // #308: the toggle hands the slot on, and keeps or reads none.
            ("the toggle keeps the slot in a stored member", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: "    private let latch: RemoteApprovalsLatch\n",
                                        with: "    private let latch: RemoteApprovalsLatch\n    private let keys: PairedKeyStore\n") }),
            ("the toggle reads the slot", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: "        let latch = RemoteApprovalsLatch()\n",
                                        with: "        let latch = RemoteApprovalsLatch()\n        _ = keys.read()\n") }),
            ("the toggle keeps a reading", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nlet zzRead: PairedPhoneRead? = nil" }),
            // #316: the arming check's one read, and no other.
            ("a second read in the arming check", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: checkRead, with: checkRead + "            _ = keys.read()\n") }),
            ("the check's read kept as a reading", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: checkRead, with: "            let zzRead: PairedPhoneRead = keys.read()\n"
                                            + "            guard case .paired = zzRead else { return false }\n") }),
            ("the check handed another slot", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: "recordPath: recordPath, keys: keys),",
                                        with: "recordPath: recordPath, keys: PairedKeyStore(items: spare, unpairs: spareRecord, liveMarker: spareMarker)),") }),
            ("the slot's entry moved", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: "copy: ForwardedCopy?, keys: PairedKeyStore,", with: "copy: ForwardedCopy?, keys: PairedKeyStore?,") }),
            ("the pairing arms", Self.mutate(sources, Self.controllerFile) { $0 + "\nlet zzArmed = { true }\nlet armed = zzArmed" }),
            ("the pairing builds a verifier input", Self.mutate(sources, Self.ceremonyFile) {
                $0 + "\nlet zz: DecisionEvidence? = nil" }),
            ("the pairing turns the toggle on", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "remoteApprovals?.setEnabled(false)", with: "remoteApprovals?.setEnabled(true)") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.unwiredFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: names that only start like the pairing types,
        // and a whole-line comment naming them, in the approval files.
        #expect(Self.unwiredFailures(Self.mutate(sources, ApprovalChannelStructureTests.intakeFile) {
            $0 + "\nlet pairedKeyStoreCount = 0, PairedPhoneReadings = 1"
                + LidGuardStructureTests.codeOnly("\n/// never a PairedKeyStore kept, never a PairedPhoneRead handed in")
        }).isEmpty)
    }

    // MARK: - 4. The C1 tests touch nothing live

    /// AMENDED (S-PAIR-C1.5, #170): and the live transport's tests, which
    /// play CloudKit's part on the real operations through a scripted
    /// database — never the live one or its factory. AMENDED (#316): and
    /// the slot's read deadline's, over an item whose reads they hold.
    /// AMENDED (#339): and the live marker's.
    /// AMENDED (#355): and the signer's and the pairing v2 fixtures'.
    static let testFiles = ["PairingCeremonyTests.swift", "PairingControllerTests.swift", "PairingPresentationTests.swift",
                            "PairingResponseReaderTests.swift", "PairedKeyStoreTests.swift", "PairingFingerprintVectorTests.swift",
                            "CloudKitPairingRecordsTests.swift", "KeychainReadDeadlineTests.swift", "PairingLiveMarkerTests.swift",
                            "MacSignerTests.swift", "PairingV2Fixtures.swift"]
    /// The live parts: the real keychain items and bindings (split so no
    /// test file spells them), the real defaults, the app's factories, the
    /// live tick, the system random source, the announcer, and CloudKit's
    /// container and database (and, since S-PAIR-C1.5, the live pairing
    /// database and its factory).
    static let liveTokens = ["pairedPhone" + "Keychain", "login" + "Keychain", "security" + "Framework", "Sec" + "Item",
                             "UserDefaults.standard", "makeIfEnabled(", "TimerPairingTicker", "secureNonce", "Pairing" + "Announcer",
                             "CKContainer", "CKDatabase", "SecRandomCopyBytes", "NSApp.", "makeKeyAndOrderFront",
                             "makeLive" + "PairingDatabase", "Live" + "PairingRecordDatabase",
                             // #247: the real outstanding-Unpair record (lock 9).
                             realRecord,
                             // #339: the real live marker and its file (lock 9).
                             realMarker, realLiveFile,
                             // #355: the real pairing item, the Secure Enclave and the
                             // live enclave seam's construction (lock 13).
                             "pairingV2" + "Keychain", "Secure" + "Enclave", "MacEnclaveSigner(", "MacEnclaveSigner.init"]

    static func liveFailures(_ tests: Sources) -> [String] {
        tests.flatMap { name, text in
            liveTokens.filter { text.contains($0) }.map { "'\($0)' in \(name) — the C1 tests touch nothing live" }
        }
    }

    @Test func theC1TestsTouchNothingLive() throws {
        let directory = LidGuardStructureTests.repoRoot().appendingPathComponent("Tests/NapCatTests")
        let tests: Sources = try Self.testFiles.map {
            ($0, LidGuardStructureTests.codeOnly(try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8)))
        }
        #expect(tests.allSatisfy { !$0.text.isEmpty }, "vacuity: every listed file was read")
        #expect(Self.liveFailures(tests).isEmpty, "\(Self.liveFailures(tests))")
        for planted in ["let k = KeychainTopicStore." + "pairedPhone" + "Keychain", "let d = UserDefaults.standard",
                        "let p = PairingController.makeIfEnabled(remoteApprovals: r, keys: k, defaults: d)",
                        "let t = TimerPairingTicker { }", "let n = PairingController.secureNonce()",
                        "Pairing" + "Announcer.post(\"x\")", "let e = MacEnclaveSigner()", "let e: MacEnclave = MacEnclaveSigner.init()",
                        "let k = try? Secure" + "Enclave.P256.Signing.PrivateKey()"] {
            let mutant = tests.map { $0.name == "PairingControllerTests.swift" ? ($0.name, $0.text + "\n" + planted) : $0 }
            #expect(!Self.liveFailures(mutant).isEmpty, "canary '\(planted)' was NOT caught")
        }
        // The keychain lock's own binding list covers the new item too.
        #expect(KeychainTopicStoreTests.bindingTokens.contains("pairedPhone" + "Keychain"),
                "no test file can name the real paired-key item")
    }

    // MARK: - 5. The sheet's keys: Esc ends it, nothing answers Return

    /// The sheet's key bindings, whole (design review H2): Esc
    /// (`.cancelAction`, which needs no focus) on the state's Cancel, Done
    /// or Close and on S1c's faceless Cancel — each only ends the sheet — and
    /// nothing on Return, so the pairing is committed by a click on Codes
    /// Match alone and no key meant for one screen lands on the next.
    static let shortcutSites: [String: [String: Int]] = [
        sheetFile: ["button.keyboardShortcut(.cancelAction)": 1, ".keyboardShortcut(.cancelAction)": 1],
    ]
    static let escapeBindings = [
        "var isEscape: Bool { [.cancel, .done, .close].contains(self) }",
        "var escape: Action { actions.first(where: \\.isEscape) ?? .cancel }",
        "actionButton(action, isEscape: action == content.escape)",
        "if isEscape { button.keyboardShortcut(.cancelAction) } else { button }",
        "if !content.actions.contains(content.escape) { Button(content.escape.title) { perform(content.escape) }"
            + " .keyboardShortcut(.cancelAction) .hidden() .accessibilityHidden(true) }",
        "case .cancel, .done, .close: pairing.cancel()",
        ".onExitCommand { pairing.cancel() }",
    ]
    /// What else could put a key on the sheet.
    static let otherKeyTokens = [#"\.defaultAction\b"#, #"\bKeyEquivalent\b"#, #"\bKeyboardShortcut\b"#, #"\.return\b"#,
                                 #"\bkeyEquivalent\b"#, #"\.onKeyPress\b"#, #"\.onSubmit\b"#, #"\bNSEvent\b"#]

    static func keyboardFailures(_ sources: Sources) -> [String] {
        let sheet = text(sheetFile, in: sources)
        guard sheet.contains("struct PairingSheetView") else { return ["the sheet is missing — the keyboard lock would be vacuous"] }
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(sheet) {
            for token in otherKeyTokens where ApprovalRecordPathStructureTests.hits(token, in: copy) {
                failures.append("'\(token)' in \(sheetFile) — nothing on the sheet answers Return, or any key but Esc")
            }
        }
        failures += appSiteFailures(#"\bkeyboardShortcut\b"#, in: sources.filter { $0.name == sheetFile }, allowed: shortcutSites,
                                    rule: "Esc is the only key: on the button that ends the sheet, and on S1c's faceless Cancel")
        let flat = MenuPanelStructureTests.flat(sheet)
        for binding in escapeBindings where ApprovalChannelStructureTests.count(binding, in: flat) != 1 {
            failures.append("Esc's binding moved or is gone: \(binding)")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func escEndsTheSheetAndNothingAnswersReturn() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.keyboardFailures(sources).isEmpty, "\(Self.keyboardFailures(sources))")
        let sheet = Self.sheetFile
        let mutants: [(String, Sources)] = [
            ("Codes Match the default again", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "actionButton(action, isEscape: action == content.escape)",
                                        with: "actionButton(action, isEscape: action == content.escape)"
                                            + ".keyboardShortcut(action == .codesMatch ? .defaultAction : nil)") }),
            ("the last button the default again", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "            button.keyboardShortcut(.cancelAction)\n        } else {\n            button\n",
                                        with: "            button.keyboardShortcut(.cancelAction)\n        } else {\n"
                                            + "            button.keyboardShortcut(KeyboardShortcut(\"\\r\", modifiers: []))\n") }),
            ("Esc dropped from the escape button", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "            button.keyboardShortcut(.cancelAction)\n", with: "            button\n") }),
            ("Esc dropped from S1c", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "                        .keyboardShortcut(.cancelAction)\n                        .hidden()",
                                        with: "                        .hidden()") }),
            ("Esc on a deciding button", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "[.cancel, .done, .close].contains(self)", with: "[.cancel, .done, .close, .startOver].contains(self)") }),
            ("S1c's Esc decides", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "actions.first(where: \\.isEscape) ?? .cancel", with: "actions.first(where: \\.isEscape) ?? .theyDontMatch") }),
            ("Return by a key press", Self.mutate(sources, sheet) {
                $0.replacingOccurrences(of: "        .onExitCommand { pairing.cancel() }\n",
                                        with: "        .onExitCommand { pairing.cancel() }\n        .onKeyPress(.return) { .handled }\n") }),
            ("a backticked default", Self.mutate(sources, sheet) {
                $0 + "\nlet zz = KeyboardShortcut.`defaultAction`" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.keyboardFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - 6. The nonce is fresh, and the app's controller is the wired one

    /// The C1 security review's R4. The system's random source fills the
    /// whole nonce: `secureNonce`, whole, its size the wire's
    /// `pairingNonceByteCount` (M5 drew 2 random bytes into the 32). The
    /// app's one controller is `makeIfEnabled`'s, whole: the record source
    /// (since S-PAIR-C1.5 the live `CloudKitPairingRecords`; the C1 stub
    /// `NoPairingRecords` is gone — ApprovalRecordPathStructureTests lock 10),
    /// and no seam overridden there or by a changed
    /// default in the init (M6 passed a fixed nonce). And nothing else builds
    /// a controller, however it is spelled: `PairingController(` at its one
    /// site; every call of the init names `readRemembered` (it has no
    /// default), so a typed `.init(` is a site too; no unapplied init, alias,
    /// extension or bound generic; and no `type(of:)` anywhere, whose
    /// dynamic type would reach the init with neither name nor label.
    static let secureNonceHead = "nonisolated static func secureNonce() -> [UInt8]? {"
    /// #355: the commit's self-test nonce: the system's, never the
    /// ceremony's.
    static let commitSelfTestLine = "guard let testNonce = Self.secureNonce(), !state.isNonce(testNonce) else { return false }"
    static let secureNonceBody = secureNonceHead
        + " var bytes = [UInt8](repeating: 0, count: \(ApprovalSigning.pairingNonceByteCount))"
        + " return SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess ? bytes : nil }"
    static let nonceDefaultLine = "makeNonce: @escaping () -> [UInt8]? = PairingController.secureNonce,"
    /// AMENDED (#355, deliberate): the init takes the enclave seam, with no
    /// default, so no caller reaches the Secure Enclave unless it hands the
    /// live one in (`makeIfEnabled` alone does).
    static let initHead = "init(source: any PairingRecordSource, keys: PairedKeyStore, enclave: any MacEnclave,"
        + " readRemembered: @escaping () -> String?, writeRemembered: @escaping (String?) -> Void,"
        + " " + nonceDefaultLine
        + " clock: @escaping () -> Date = Date.init, killSwitch: @escaping () -> Void,"
        + " willCommit: @escaping () -> Void, didCommit: @escaping () -> Void,"
        + " audit: @escaping (PairingAudit) -> Void = PairingLog.record,"
        + " makeTicker: @escaping TickerFactory = { TimerPairingTicker($0) }) {"
    /// AMENDED (S-PAIR-C1.5, #170): the record source is the live one
    /// (`CloudKitPairingRecords` over the probe-gated live database; the C1
    /// stub is gone), and the remembered name is read from the app's own
    /// persistent domain only — never the defaults search list.
    static let readRememberedLine = "readRemembered: { Self.rememberedName(in: defaults.persistentDomain(forName: domain)) },"
    /// AMENDED (the Replies switch, deliberate): the factory takes the
    /// Replies controller, and hands on two closures more: a commit ends
    /// every open reply first, and has Replies read again once it returned.
    /// The kill switch ends Replies, then switches the toggle off.
    static let killSwitchLine =
        "killSwitch: { [weak remoteApprovals, weak replies] in replies?.unpaired(); remoteApprovals?.setEnabled(false) },"
    static let commitHooksLine =
        "willCommit: { [weak replies] in replies?.pairingReplaced() }, didCommit: { [weak replies] in replies?.reconcile() })"
    static let makeIfEnabledBody = "static func makeIfEnabled(remoteApprovals: RemoteApprovalsController?,"
        + " replies: RepliesController?, keys: PairedKeyStore,"
        + " defaults: UserDefaults) -> PairingController? {"
        + " guard let remoteApprovals else { return nil }"
        + " let domain = Bundle.main.bundleIdentifier ?? \"\""
        + " return PairingController( " + PhoneTransportStructureTests.pairingWiring
        + " enclave: MacEnclaveSigner(),"
        + " " + readRememberedLine
        + " writeRemembered: { name in"
        + " if let name { defaults.set(name, forKey: DefaultsKey.pairingRecordToDelete) }"
        + " else { defaults.removeObject(forKey: DefaultsKey.pairingRecordToDelete) } },"
        + " " + killSwitchLine + " " + commitHooksLine + " }"
    /// AMENDED (#205): the remote-approvals toggle is read from the app's own
    /// persistent domain too — by its one reader, which its factory alone
    /// calls, on the app's own domain name — so a launch argument, the global
    /// domain or a registered default can never turn it on.
    /// AMENDED (#316): the line names the switch's own key; the key it used
    /// before is retired and never read. AMENDED (#326): the switch's
    /// own key once more, its earlier keys retired.
    static let toggleReadLine: String =
        "RemoteApprovalsPolicy.enabled(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsAnswersEnabled],"
    static let toggleReaderHead: String = "nonisolated static func storedToggle(_ defaults: UserDefaults, domain: String) -> Bool {"
    static let toggleReaderCall: String = "readStored: { Self.storedToggle(defaults, domain: Bundle.main.bundleIdentifier ?? \"\") },"
    /// AMENDED (#303): the prompt lifetime is read from the app's own
    /// persistent domain by its one reader, in the toggle's file, and from
    /// nowhere else.
    static let lifetimeReadLine: String = "RemoteApprovalsPolicy.promptLifetimeSeconds(stored: "
        + "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsPromptLifetimeSeconds])"
    /// AMENDED (#312): the remembered prompts are read from the app's own
    /// persistent domain by their one reader, in the toggle's file, and from
    /// nowhere else.
    static let rememberedPromptsReadLine: String =
        "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRememberedPrompts]"
    /// AMENDED (#285): the old plaintext topic key is moved and retired from
    /// the app's own persistent domain only — its two reads in the move and
    /// two in the retire step, each of the key alone.
    static let topicMoveFile: String = "DefaultsKeys.swift"
    static let topicMoveReadLines: [String: Int] = [
        "guard let stored = defaults.persistentDomain(forName: domain)?[key] else { return .nothingToMove }": 1,
        "guard defaults.persistentDomain(forName: domain)?[key] == nil else { return .kept(legacy) }": 1,
        "guard defaults.persistentDomain(forName: domain)?[key] != nil else { return true }": 1,
        "return defaults.persistentDomain(forName: domain)?[key] == nil": 1,
    ]

    /// AMENDED (#268): the outstanding-Unpair record's second copy is read
    /// from the app's own persistent domain by its store's one read, in the
    /// record's file, and from nowhere else.
    static let recordFile: String = "UnpairRecord.swift"
    static let copyReadLine: String =
        "guard let stored = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsUnpairOutstanding] else {"

    static let freshSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        // AMENDED (#355, deliberate): and the self-tests' nonces, from the
        // system's source itself at the Mac key's making and at the commit,
        // never from the init's seam, never the ceremony's.
        (#"\bsecureNonce\b"#, [controllerFile: [secureNonceHead: 1, nonceDefaultLine: 1,
                                                 "guard let testNonce = Self.secureNonce(), testNonce != nonce,": 1,
                                                 commitSelfTestLine: 1]],
         "the system nonce is defined once and is the init's default and the self-tests' source, nothing else"),
        (#"\bmakeNonce\b"#, [controllerFile: ["private let makeNonce: () -> [UInt8]?": 1, nonceDefaultLine: 1,
                                              "self.makeNonce = makeNonce": 2, "guard let nonce = makeNonce() else {": 1]],
         "the nonce source is the init's, kept as handed, called by begin alone"),
        (ApprovalRecordPathStructureTests.constructionPattern("PairingController"), [controllerFile: ["return PairingController(": 1]],
         "the app's controller is built by makeIfEnabled alone"),
        (#"\breadRemembered\s*:"#, [controllerFile: ["private let readRemembered: () -> String?": 1,
                                                     "readRemembered: @escaping () -> String?, writeRemembered: @escaping (String?) -> Void,": 1,
                                                     readRememberedLine: 1]],
         "every call of the controller's init names readRemembered — makeIfEnabled's is the one"),
        // S-PAIR-C1.5 (#170): the app's own persistent domain is read once,
        // by the remembered name's one reader — and (#205) once more, by the
        // remote-approvals toggle's one reader — and (#285) by the old topic
        // key's move and retire step, at their four pinned lines — and
        // (#303) by the prompt lifetime's one reader — and (#312) by the
        // remembered prompts' one reader — and (#268) by the outstanding-Unpair
        // record's second copy's one read — and (stop remote control) by the
        // stop flag's one reader and the stop handler's read-back — and (the
        // Replies switch) by its one reader. AMENDED (#388, deliberate): and
        // by the remembered reply record names' one reader. AMENDED (#394,
        // deliberate): and by the kept Replies note's one reader.
        (#"\bpersistentDomain\b"#, [controllerFile: [readRememberedLine: 1],
                                    ApprovalChannelStructureTests.toggleFile: [toggleReadLine: 1, lifetimeReadLine: 1,
                                                                               rememberedPromptsReadLine: 1],
                                    topicMoveFile: topicMoveReadLines, recordFile: [copyReadLine: 1],
                                    stopGateFile: [stopFlagReadLine: 1, stopFlagReadBackLine: 1],
                                    ReplyLinkHostStructureTests.switchFile: [repliesReadLine: 1, RepliesStructureTests.namesReadLine: 1,
                                                                             RepliesStructureTests.noteReadLine: 1]],
         "the app's own persistent domain is read by the remembered name's reader, the toggle's, the prompt lifetime's, "
            + "the remembered prompts', the old topic key's move and retire step, the Unpair record's copy, the stop flag's "
            + "reader and read-back, the Replies switch's reader, the remembered reply names' and the kept Replies note's, nothing else"),
        (#"\brememberedName\b"#, [controllerFile: [readRememberedLine: 1,
                                                   "nonisolated static func rememberedName(in domain: [String: Any]?) -> String? {": 1]],
         "the remembered name has one reader, called by makeIfEnabled alone"),
        // #205: the toggle's reader is called by its factory alone, on the
        // app's own domain name. AMENDED (stop remote control, deliberate):
        // and by the stop handler's read-back of the switch's off.
        (#"\bstoredToggle\b"#, [ApprovalChannelStructureTests.toggleFile: [toggleReaderHead: 1, toggleReaderCall: 1],
                                stopGateFile: ["return !RemoteApprovalsController.storedToggle(defaults, domain: domain)": 1]],
         "the toggle has one reader, called by its factory and the stop handler's read-back alone, on the app's own domain"),
    ]
    static let repliesReadLine = "StoredReplies(own: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRepliesEnabled],"
    static let stopGateFile = "RemoteStopGate.swift"
    static let stopFlagReadLine = "reading(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped],"
    static let stopFlagReadBackLine = "let own: Any? = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped]"
    static let rememberedNameBody = "nonisolated static func rememberedName(in domain: [String: Any]?) -> String? {"
        + " domain?[DefaultsKey.pairingRecordToDelete] as? String }"
    /// A dynamic type, taken anywhere in the four targets (none takes one).
    static let dynamicType = #"\btype\s*\(\s*of\s*:"#

    static func freshFailures(_ sources: Sources) -> [String] {
        let controller = text(controllerFile, in: sources)
        guard controller.contains("final class PairingController") else {
            return ["the controller is missing — the fresh-nonce lock would be vacuous"]
        }
        var failures: [String] = []
        let flat = MenuPanelStructureTests.flat(controller)
        for (body, what) in [(secureNonceBody, "secureNonce fills the wire's whole nonce from SecRandomCopyBytes — exactly as pinned"),
                             (initHead, "the init's seams default to the live ones — exactly as pinned"),
                             (makeIfEnabledBody, "makeIfEnabled builds the controller on the live record source, reading the "
                                + "remembered name from the app's own domain, no seam overridden — exactly as pinned"),
                             (rememberedNameBody, "the remembered name is the app domain's text, nothing else — exactly as pinned")]
        where ApprovalChannelStructureTests.count(body, in: flat) != 1 {
            failures.append(what)
        }
        for (pattern, allowed, rule) in freshSites {
            failures += appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                if ApprovalRecordPathStructureTests.hits(ApprovalRecordPathStructureTests.indirectConstructionPattern("PairingController"),
                                                         in: copy) {
                    failures.append("\(name) reaches the controller's init unnamed (an unapplied init, the metatype, an alias, "
                                    + "an extension, a subclass or a bound generic)")
                }
                if ApprovalRecordPathStructureTests.hits(dynamicType, in: copy) {
                    failures.append("\(name) takes a dynamic type (type(of:)) — the road to an init with no name in sight")
                }
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theNonceIsFreshAndTheAppsControllerIsTheWiredOne() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.freshFailures(sources).isEmpty, "\(Self.freshFailures(sources))")
        let controller = Self.controllerFile
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let wiring = "            killSwitch: { [weak remoteApprovals, weak replies] in"
        let mutants: [(String, Sources)] = [
            // The review's M5 and M6, as planted.
            ("M5: nonce entropy cut to 16 bits", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)",
                                        with: "SecRandomCopyBytes(kSecRandomDefault, 2, &bytes)") }),
            ("M6: the production wiring passes a fixed nonce", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: wiring, with: "            makeNonce: { [UInt8](repeating: 7, count: 32) },\n" + wiring) }),
            // … and their neighbours.
            ("a shorter nonce", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "[UInt8](repeating: 0, count: 32)", with: "[UInt8](repeating: 0, count: 16)") }),
            ("the random source's answer ignored", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "== errSecSuccess ? bytes : nil", with: "!= 0 ? bytes : bytes") }),
            ("the init's default nonce fixed", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "= PairingController.secureNonce,", with: "= { [UInt8](repeating: 7, count: 32) },") }),
            ("the nonce source swapped as it is kept", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "        self.makeNonce = makeNonce\n", with: "        self.makeNonce = { [UInt8](repeating: 7, count: 32) }\n") }),
            ("the clock overridden in the wiring", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: wiring, with: "            clock: { Date(timeIntervalSince1970: 0) },\n" + wiring) }),
            ("another record source in the wiring", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "source: CloudKitPairingRecords(database: { CloudKitMessageSender.makeLivePairingDatabase() }), keys: keys,",
                                        with: "source: SpareRecords(), keys: keys,") }),
            // S-PAIR-C1.5 (#170): the remembered name read through the
            // defaults search list again, from another domain, or as more
            // than text; and a second reader of the persistent domain.
            ("the remembered name read through the search list", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: Self.readRememberedLine,
                                        with: "readRemembered: { defaults.string(forKey: DefaultsKey.pairingRecordToDelete) },") }),
            ("the remembered name read from the global domain", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "let domain = Bundle.main.bundleIdentifier ?? \"\"",
                                        with: "let domain = UserDefaults.globalDomain") }),
            ("the remembered name taken in any form", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "domain?[DefaultsKey.pairingRecordToDelete] as? String",
                                        with: "domain?[DefaultsKey.pairingRecordToDelete].map { \"\\($0)\" }") }),
            ("a second reader of the persistent domain", Self.mutate(sources, controller) {
                $0 + "\nextension PairingController { static func zz(_ d: UserDefaults) -> Any? { d.persistentDomain(forName: \"x\") } }" }),
            ("a second reader of the kept Replies note", Self.mutate(sources, ReplyLinkHostStructureTests.switchFile) {
                $0 + "\nextension RepliesController { static func zz(_ defaults: Store, domain: String) -> Bool {\n"
                    + "    " + RepliesStructureTests.noteReadLine + ".isGone } }" }),
            ("a second controller in the app", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = PairingController(source: s, keys: k, readRemembered: r, writeRemembered: w, killSwitch: {})" }),
            ("a second controller, init-spelled", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = PairingController.init(source: s, keys: k, readRemembered: r, writeRemembered: w, killSwitch: {})" }),
            ("a second controller by typed implicit init", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz: PairingController = .init(source: s, keys: k, readRemembered: r, writeRemembered: w, killSwitch: {})" }),
            ("a second controller through an unapplied init", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = PairingController.init" }),
            ("a second controller through a live one's dynamic type", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nfunc zz(_ p: PairingController) -> Any { type(of: p).init }" }),
            ("a convenience init in an extension", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nextension PairingController { convenience init(fixed: Bool) { self.init(source: s, keys: k, "
                    + "readRemembered: r, writeRemembered: w, makeNonce: { nil }, killSwitch: {}) } }" }),
            ("a second nonce source", Self.mutate(sources, controller) {
                $0 + "\nenum ZZ { nonisolated static func secureNonce(_ n: Int) -> [UInt8]? { [UInt8](repeating: 7, count: n) } }" }),
            ("a backticked second controller", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = `PairingController`(source: s, keys: k, readRemembered: r, writeRemembered: w, killSwitch: {})" }),
            // #205: the toggle read through the search list alone, from the
            // global domain, or by a second caller; and a third reader of the
            // persistent domain beside the two, in the toggle or the model.
            ("the toggle read through the search list alone", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsAnswersEnabled],",
                                        with: "stored: defaults.object(forKey: DefaultsKey.remoteApprovalsAnswersEnabled),") }),
            ("the toggle read from the global domain", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "domain: Bundle.main.bundleIdentifier ?? \"\") },", with: "domain: UserDefaults.globalDomain) },") }),
            ("the toggle's reader called again", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = RemoteApprovalsController.storedToggle(.standard, domain: \"x\")" }),
            ("a third reader of the persistent domain, in the toggle", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { static func zz(_ d: UserDefaults) -> Any? { d.persistentDomain(forName: \"x\") } }" }),
            ("a third reader of the persistent domain, in the model", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = UserDefaults.standard.persistentDomain(forName: \"com.muratalkan.napcat\")" }),
            // #285: another reader beside the topic move's four lines.
            ("a third read of the domain by the Replies wiring", Self.mutate(sources, ReplyLinkHostStructureTests.switchFile) {
                $0 + "\nextension RepliesController { static func zz(_ d: UserDefaults) -> Any? { d.persistentDomain(forName: \"x\") } }" }),
            ("another reader of the persistent domain, beside the topic move", Self.mutate(sources, Self.topicMoveFile) {
                $0 + "\nextension TopicKeychainMigration { static func zz(_ d: UserDefaults) -> Any? { d.persistentDomain(forName: \"x\") } }" }),
            // #303: the prompt lifetime read through the search list, from
            // the global domain, or by a second reader.
            ("the prompt lifetime read through the search list", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsPromptLifetimeSeconds])",
                                        with: "stored: defaults.object(forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds))") }),
            ("the prompt lifetime read from the global domain", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsPromptLifetimeSeconds]",
                                        with: "defaults.persistentDomain(forName: UserDefaults.globalDomain)?"
                                            + "[DefaultsKey.remoteApprovalsPromptLifetimeSeconds]") }),
            ("a second reader of the prompt lifetime", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { static func zz(_ d: UserDefaults) -> Int { "
                    + "RemoteApprovalsPolicy.promptLifetimeSeconds(stored: d.persistentDomain(forName: \"x\")?[\"k\"]) } }" }),
            // #312: the remembered prompts read through the search list, from
            // the global domain, or by a second reader.
            ("the remembered prompts read through the search list", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.rememberedPromptsReadLine,
                                        with: "defaults.object(forKey: DefaultsKey.remoteApprovalsRememberedPrompts)") }),
            ("the remembered prompts read from the global domain", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.rememberedPromptsReadLine,
                                        with: "defaults.persistentDomain(forName: UserDefaults.globalDomain)?[DefaultsKey.remoteApprovalsRememberedPrompts]") }),
            ("a second reader of the remembered prompts", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { static func zz(_ d: UserDefaults) -> Any? { "
                    + "d.persistentDomain(forName: \"x\")?[DefaultsKey.remoteApprovalsRememberedPrompts] } }" }),
            // #268: the Unpair record's copy read through the search list,
            // from the global domain, or by a second reader.
            ("the Unpair record's copy read through the search list", Self.mutate(sources, Self.recordFile) {
                $0.replacingOccurrences(of: "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsUnpairOutstanding]",
                                        with: "defaults.object(forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)") }),
            ("the Unpair record's copy read from the global domain", Self.mutate(sources, Self.recordFile) {
                $0.replacingOccurrences(of: "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsUnpairOutstanding]",
                                        with: "defaults.persistentDomain(forName: UserDefaults.globalDomain)?"
                                            + "[DefaultsKey.remoteApprovalsUnpairOutstanding]") }),
            ("a second reader of the Unpair record's copy", Self.mutate(sources, Self.recordFile) {
                $0 + "\nextension UnpairRecordPreference { func zz() -> Any? { "
                    + "defaults.persistentDomain(forName: \"x\")?[DefaultsKey.remoteApprovalsUnpairOutstanding] } }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.freshFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // #205 vacuity: the toggle's two pinned lines are where the canaries
        // plant; and an over-match control — words that only contain the
        // pinned ones.
        for line in [Self.toggleReadLine, Self.toggleReaderCall, Self.lifetimeReadLine] {
            #expect(ApprovalChannelStructureTests.count(line, in: Self.text(toggle, in: sources)) == 1, "vacuity: '\(line.prefix(40))'")
        }
        #expect(ApprovalChannelStructureTests.count(Self.copyReadLine, in: Self.text(Self.recordFile, in: sources)) == 1,
                "vacuity: the Unpair record's copy is read where the canaries plant")
        let wordsOnly: Sources = Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet storedToggles = 1, persistentDomains = 2" }
        #expect(wordsOnly.map { $0.text } != sources.map { $0.text } && Self.freshFailures(wordsOnly).isEmpty,
                "over-match: \(Self.freshFailures(wordsOnly))")
        // Over-match controls: the controller held, passed and asked for its
        // factory (the app's own uses); words that only contain the pinned
        // ones; and a whole-line comment naming the shapes.
        #expect(Self.freshFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nfunc zz(_ p: PairingController?) -> PairingController? { p }"
                + "\nlet secureNonceCount = 1, makeNonces = 2, readRememberedName = 3, typeOfThing = 4, subtype = 5"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never PairingController(…), never type(of: p).init, never secureNonce()")
        }).isEmpty)
    }

    // MARK: - 7. Nothing reflects, and the code never prints (S-PAIR-C1.5, the C1 security delta check)

    /// The C1 security delta check's follow-ups (a)-(c), its MN1 probe as planted: a
    /// `Mirror` reached the paired-key slot's private item from a file
    /// holding the controller, and an accessibility hint carried
    /// `String(describing:)` of the sheet's content.
    /// (a) No reflection in the four targets — `Mirror` by any spelling, and
    ///     the runtime's underscored field readers — but the redactions' own
    ///     childless mirrors, on their pinned lines. (`ObservedStayAwakeMirror`
    ///     and its kin are other words.)
    /// (b) The values that hold the nonce (the state machine; the event that
    ///     hands it in) or the payload (the sheet's content; the QR view)
    ///     describe, debug-describe and reflect as their type's name alone:
    ///     each conformance pinned whole, the type's own, so it holds however
    ///     and wherever the value is described (the behaviour is
    ///     `PairingPresentationTests.theCodeIsNeverPrintedDumpedOrReflected`).
    /// (c) The QR view is named at its declaration, its redaction and its one
    ///     use, nowhere else in the four targets.
    ///
    /// AMENDED (S-PAIR-C1.5, the C1.5 security review's R1 and R5): its RP1
    /// wrote a fake key into the slot from MenuStateModel through
    /// `[pairing].customMirror.descendant(0, "keys", "items")` — no `Mirror`
    /// named — and its RP5 rendered a second sheet view off screen. So:
    /// (a) also bans `descendant` and every `_forEachField…` reader, and
    ///     `customMirror` is named by the redactions' declarations alone (no
    ///     mirror is read or walked);
    /// (b) also covers what leads to the paired-key slot — the controller
    ///     (on its declaration: an extension of it is banned, lock 6), the
    ///     slot and the keychain store — so no print, description or
    ///     `Mirror`-based walk, through any wrapper, reaches the slot's item
    ///     or the real calls (the behaviour is
    ///     `PairingControllerTests.noReflectionReachesThePairedKeySlot` and
    ///     `KeychainTopicStoreTests.theStoreReflectsAndPrintsNothing`). The
    ///     runtimes' own readers ignore the redaction: the bans of (a) stop
    ///     the Swift runtime's field reader by name and the ObjC runtime's
    ///     ivar reader; raw-pointer reads remain the accepted R-1 residual
    ///     (AMENDED again below);
    /// (c) also pins the sheet view to its declaration and its one
    ///     presentation, and bans rendering a view, a window or the screen
    ///     to an image or a document off screen, in the four targets.
    static let reflectionPattern = #"\bMirror\b|\b_forEachField\w*|\b_reflect\b|\b_getChild\w*|\bdescendant\b"#
    static let structMirror = "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }"
    static let enumMirror = "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }"
    static let classMirror = "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }"
    /// The alert topic the gate's floor is handed (#253): a public type of
    /// the wire, so its members are public, its conformance on its
    /// declaration.
    static let floorFile = "ApprovalFloor.swift"
    static let topicMirror = "public " + enumMirror
    /// #420: a session alert's project name, untested and as a label: two
    /// public types of the wire, each redacted like the topic.
    static let alertLabelFile = "AlertProjectLabel.swift"
    static let alertLabelMirror = "public " + structMirror
    static func alertLabelMembers(_ text: String) -> String {
        "public var description: String { \"" + text + "\" } public var debugDescription: String { description } " + alertLabelMirror
    }
    /// #316: the paired key's read deadline, which holds the slot's item.
    static let deadlineFile = "KeychainReadDeadline.swift"
    /// Each line holds two matches (the type and its construction).
    /// AMENDED (#316, deliberate): the read deadline's one redaction line.
    /// AMENDED (#355, deliberate): the signer's three redaction lines — the
    /// Mac key block, the signer's read and a restored key.
    /// AMENDED (#371, deliberate): the reply values' redactions, each on its
    /// type's declaration — the signer's five (the slot's pairing digest,
    /// the offer's and the status's terms, the signed offer and status), the
    /// gate's shown value — and the reply evidence's, in the reply records'
    /// file.
    /// AMENDED (#395, deliberate): and a round's answer, which holds reply
    /// records unread, on its type's declaration in the same file (was: the
    /// reply evidence's alone there).
    static let mirrorSites: [String: [String: Int]] = [
        signerFile: [structMirror: 14, enumMirror: 2],
        replyGateFile: [structMirror: 2],
        ApprovalRecordPathStructureTests.replyRecordsFile: [structMirror: 4],
        ceremonyFile: [structMirror: 2, enumMirror: 2],
        sheetFile: [structMirror: 2, "nonisolated " + structMirror: 2],
        controllerFile: ["nonisolated " + classMirror: 2],
        slotFile: [structMirror: 2],
        storeFile: [structMirror: 2],
        floorFile: [topicMirror: 2],
        deadlineFile: [classMirror: 2],
        // AMENDED (#420, deliberate): the alert name's two redaction lines
        // (was: no such file).
        alertLabelFile: [alertLabelMirror: 4],
    ]
    /// R1: `customMirror` is named once on each of those lines — its
    /// declaration — and nowhere else. AMENDED (#355): a line's text may
    /// stand twice in a file (the signer's two struct redactions): once per
    /// line, half its two matches a line.
    static let customMirrorSites = mirrorSites.mapValues { lines in lines.mapValues { $0 / 2 } }
    /// #355: the signer's file.
    static let signerFile = "MacSigner.swift"
    /// #371: the offer's context gate's file.
    static let replyGateFile = "ReplyOfferContext.swift"
    /// #371: a reply value's redaction, on its declaration: the conformance
    /// line, then its three members.
    static func replyRedaction(_ file: String, _ declaration: String, _ type: String) -> [(file: String, block: String)] {
        [(file, declaration + ": Sendable, " + redactionConformances + " {"), (file, members(type, structMirror))]
    }
    static let redactionConformances = "CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable"
    static let conformance = ": " + redactionConformances + " {"
    static func members(_ text: String, _ mirror: String, nonisolated: Bool = false) -> String {
        let prefix = nonisolated ? "nonisolated " : ""
        return prefix + "var description: String { \"" + text + "\" } " + prefix + "var debugDescription: String { description } "
            + prefix + mirror
    }
    static func redaction(_ type: String, _ text: String, _ mirror: String, nonisolated: Bool = false) -> String {
        "extension " + type + conformance + " " + members(text, mirror, nonisolated: nonisolated) + " }"
    }
    /// R1: the controller's conformance is on its declaration, its members
    /// in its body (no extension of the controller is allowed, lock 6). The
    /// fixed words name no type: a `PairingController(` or a
    /// `KeychainTopicStore` in a string would be a site of locks 6 and 1.
    static let controllerDeclaration = "final class PairingController: ObservableObject, " + redactionConformances + " {"
    /// #316: the read deadline's conformance is on its declaration too (no
    /// extension is added), its members in its body.
    static let deadlineDeclaration = "final class KeychainReadDeadline: TopicStore, " + redactionConformances + ", @unchecked Sendable {"
    /// AMENDED (#316, deliberate): the read deadline holds the slot's item,
    /// so it redacts itself, as a type: its declaration and its three
    /// members, pinned whole.
    static let pinnedRedactions: [(file: String, block: String)] = [
        (ceremonyFile, redaction("PairingCeremonyState", "PairingCeremonyState(redacted)", structMirror)),
        (ceremonyFile, redaction("PairingEvent", "PairingEvent(redacted)", enumMirror)),
        (sheetFile, redaction("PairingSheetContent", "PairingSheetContent(redacted)", structMirror)),
        (sheetFile, redaction("QRCodeView", "QR code (redacted)", structMirror, nonisolated: true)),
        (controllerFile, controllerDeclaration),
        (controllerFile, members("pairing (redacted)", classMirror, nonisolated: true)),
        (slotFile, redaction("PairedKeyStore", "paired key slot (redacted)", structMirror)),
        (storeFile, redaction("KeychainTopicStore", "keychain item (redacted)", structMirror)),
        (floorFile, "public enum ApprovalFloorTopic: Sendable, " + redactionConformances + " {"),
        (floorFile, "public var description: String { \"alert topic (redacted)\" } public var debugDescription: String { description } "
            + topicMirror),
        (deadlineFile, deadlineDeclaration),
        (deadlineFile, members("keychain read deadline (redacted)", classMirror)),
        // AMENDED (#420, deliberate): an alert's project name, untested and as
        // a label, each its declaration and its members (was: without them).
        (alertLabelFile, "public struct UntestedProjectName: Equatable, Sendable, " + redactionConformances + " {"),
        (alertLabelFile, alertLabelMembers("project name (redacted)")),
        (alertLabelFile, "public struct AlertProjectLabel: Equatable, Sendable, " + redactionConformances + " {"),
        (alertLabelFile, alertLabelMembers("project label (redacted)")),
        // #355: the Mac key block, the signer's read that holds it, and a key
        // restored from it.
        (signerFile, redaction("MacKeyBlock", "mac key block (redacted)", structMirror)),
        (signerFile, redaction("MacKeyRead", "mac key read (redacted)", enumMirror)),
        (signerFile, redaction("RestoredMacKey", "restored mac key (redacted)", structMirror)),
        // #371: the reply values, each its type's name alone.
        (ApprovalRecordPathStructureTests.replyRecordsFile, redaction("ReplyEvidence", "ReplyEvidence", structMirror)),
    ]
    /// #371: the reply values redacted on their declarations, each its
    /// type's name alone: the file, the declaration and the type.
    /// AMENDED (#395, deliberate): and a round's answer, which holds reply
    /// records unread (was: the signer's five and the gate's shown value).
    static let replyRedactionRows: [(file: String, declaration: String, type: String)] = [
        (signerFile, "struct SlotPairing", "SlotPairing"), (signerFile, "struct ReplyOfferTerms", "ReplyOfferTerms"),
        (signerFile, "struct ReplyStatusTerms", "ReplyStatusTerms"), (signerFile, "struct SignedReplyOffer", "SignedReplyOffer"),
        (signerFile, "struct SignedReplyStatus", "SignedReplyStatus"), (replyGateFile, "struct ReplyOfferShown", "ReplyOfferShown"),
        (ApprovalRecordPathStructureTests.replyRecordsFile, "struct ReplyRoundAnswer", "ReplyRoundAnswer"),
    ]
    /// Each reply value's two rows: its declaration, then its members.
    static let replyRedactions: [(file: String, block: String)] = replyRedactionRows.flatMap { (row) -> [(file: String, block: String)] in
        replyRedaction(row.file, row.declaration, row.type)
    }
    /// Every redaction the lock reads: the pinned rows, then the reply
    /// values' rows, in that order.
    static let redactions: [(file: String, block: String)] = pinnedRedactions + replyRedactions
    /// The types that redact themselves, file by file, and the members that
    /// do it: each declared once per type, in its redaction (no other
    /// `description` and the like in their files). AMENDED (#316): and the
    /// read deadline.
    /// AMENDED (#371): and the signer's five reply values, the gate's
    /// shown value and the reply evidence.
    /// AMENDED (#395, deliberate): two in the reply records' file, a round's
    /// answer the second (was: one).
    static let redactingTypes = [ceremonyFile: 2, sheetFile: 2, controllerFile: 1, slotFile: 1, storeFile: 1, floorFile: 1,
                                 // AMENDED (#420, deliberate): and the alert name's two (was: no such file).
                                 alertLabelFile: 2,
                                 deadlineFile: 1, signerFile: 8, replyGateFile: 1, ApprovalRecordPathStructureTests.replyRecordsFile: 2]
    static let redactionMembers = [#"\bvar\s+description\b"#, #"\bvar\s+debugDescription\b"#, #"\bvar\s+customMirror\b"#]
    static let qrViewSites: [String: [String: Int]] = [
        sheetFile: ["QRCodeView(payload: payload)": 1, "struct QRCodeView: View {": 1, "extension QRCodeView" + conformance: 1],
    ]
    /// R5: the sheet view, at its declaration and its one presentation (the
    /// probe's second sheet view in a hosting view, and RP5's in an image
    /// renderer, each name it).
    static let sheetViewSites: [String: [String: Int]] = [
        sheetFile: ["struct PairingSheetView: View {": 1],
        "MenuContentView.swift": ["settingsWindow.presentSheet(PairingSheetView(pairing: pairing))": 1],
    ]
    /// R5: what renders a view, a window or the screen to an image or a
    /// document off screen — SwiftUI's renderer, AppKit's cached display and
    /// PDF/EPS forms, CoreGraphics' window and display captures (a word
    /// prefix: every variant), ScreenCaptureKit's screenshots. Zero uses in
    /// the four targets.
    static let offscreenCaptureTokens = [#"\bImageRenderer\b"#, #"\bcacheDisplay\b"#, #"\bbitmapImageRepForCachingDisplay\b"#,
                                         #"\bdataWithPDF\b"#, #"\bdataWithEPS\b"#, #"\bCGWindowListCreateImage\w*"#,
                                         #"\bCGDisplayCreateImage\w*"#, #"\bSCScreenshotManager\b"#]

    static func reflectionFailures(_ sources: Sources) -> [String] {
        guard !text(ceremonyFile, in: sources).isEmpty, !text(sheetFile, in: sources).isEmpty,
              redactingTypes.keys.allSatisfy({ !text($0, in: sources).isEmpty }) else {
            return ["a pairing file is missing — the reflection lock would be vacuous"]
        }
        var failures = appSiteFailures(reflectionPattern, in: sources, allowed: mirrorSites,
                                       rule: "nothing reflects but the redactions' own childless mirrors")
        failures += appSiteFailures(#"\bcustomMirror\b"#, in: sources, allowed: customMirrorSites,
                                    rule: "customMirror is the redactions' own declaration — no mirror is read or walked")
        for (file, block) in redactions where ApprovalChannelStructureTests.count(block, in: MenuPanelStructureTests.flat(text(file, in: sources))) != 1 {
            failures.append("a value holding the code or the slot redacts itself, as a type — exactly as pinned: \(block)")
        }
        for (name, text) in sources {
            guard let expected = redactingTypes[name] else { continue }
            for member in redactionMembers where ApprovalRecordPathStructureTests.matches(member, in: text).count != expected {
                failures.append("'\(member)' in \(name) — declared by the redactions alone")
            }
        }
        failures += appSiteFailures(#"\bQRCodeView\b"#, in: sources, allowed: qrViewSites,
                                    rule: "the QR view is named at its declaration, its redaction and its one use")
        failures += appSiteFailures(#"\bPairingSheetView\b"#, in: sources, allowed: sheetViewSites,
                                    rule: "the sheet view is named at its declaration and its one presentation")
        for token in offscreenCaptureTokens {
            failures += appSiteFailures(token, in: sources, allowed: [:],
                                        rule: "nothing renders a view, a window or the screen off screen")
        }
        failures += runtimeEntryFailures(sources)
        failures += objcRuntimeFailures(sources)
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's F-A): its G1b
    /// declared the runtime's own field reader by name —
    /// `@_silgen_name("swift_reflectionMirror_count")` and `_subscript` —
    /// and read the slot's item straight through the redacted controller (at
    /// runtime it wrote an attacker's key into the fake slot). That reader
    /// is the one `_forEachField` wraps: it ignores `CustomReflectable` and
    /// reads the stored fields as declared, so no type redaction can stop it,
    /// and it names no `Mirror`, `descendant`, `customMirror` or
    /// `_forEachField` — as planted it passed every lock. So (a) also bans,
    /// in the four targets, in every scan copy, with no allowed site: an
    /// `@_silgen_name` and an `@_extern` (each declares a runtime or C entry
    /// point by name) and any `swift_reflectionMirror…` name (the reader's
    /// entry points, however they would be reached). The redactions stop
    /// printing, describing and `Mirror`-based walks; these bans, not the
    /// redactions, stop the Swift runtime's field reader by name, and the
    /// ObjC runtime bans below stop its ivar reader. Raw-pointer reads
    /// remain the accepted R-1 residual.
    static let runtimeEntryTokens = [#"\b_silgen_name\b"#, #"\b_extern\b"#, #"\bswift_reflectionMirror\w*"#]

    static func runtimeEntryFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for token in runtimeEntryTokens {
            failures += appSiteFailures(token, in: sources, allowed: [:],
                                        rule: "nothing declares a runtime entry point — the runtime's field reader ignores every redaction")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's round 2,
    /// F-D): the ObjC runtime reads a pure Swift class's stored properties
    /// too — `class_copyIvarList`, `ivar_getName` and `object_getIvar` list
    /// and read every one, and ignore `CustomReflectable` (the re-check saw
    /// the redacted controller's mirror show no child while its ivar list
    /// showed all eighteen stored properties). Its N10b walked a live
    /// database's own ivars to its private database from an extension in the
    /// sender; its N10x walked pairing → source → live → database from
    /// MenuStateModel, through the redacted controller. Neither named a
    /// banned word; each passed every suite. So (a) also bans, in the four
    /// targets, in every scan copy, with no allowed site (none today): the
    /// ObjC runtime's C API by its families' prefixes (`class_`, `object_`,
    /// `ivar_`, `method_`, `property_`, `protocol_`, `sel_`, `imp_`, `objc_`)
    /// and `NSClassFromString`. These bans and the entry-point bans above
    /// stop the Swift runtime's field reader by name and the ObjC runtime's
    /// ivar reader; raw-pointer reads remain the accepted R-1 residual.
    ///
    /// AMENDED (S-PAIR-C1.5, the delta re-check's round 3, F-F): its S5
    /// looked up `CKContainer` by `Bundle(identifier:)?.classNamed(_:)` and
    /// built a real container by `perform(NSSelectorFromString(…))` from
    /// MenuStateModel — no CloudKit import, neither factory, no entitlement
    /// probe — and its S4b sent a real request by a looked-up selector: c9
    /// banned `NSClassFromString` alone, and each passed every lock. So (a)
    /// also bans, the same way, every lookup by name — of a class
    /// (`NSClassFromString`, `classNamed`), a selector (`NSSelectorFromString`,
    /// `Selector`) or a protocol (`NSProtocolFromString`) — with no allowed
    /// site (none today; `#selector` names a declared method, and is another
    /// word). What these two bans stop, and no more: a call of the runtime's
    /// C API (its ivar, method and property readers among it), and a class,
    /// a selector or a protocol reached by a string. Raw-pointer reads remain
    /// the accepted R-1 residual.
    static let objcRuntimeTokens: [String] = [#"\b(?:class|object|ivar|method|property|protocol|sel|imp|objc)_[A-Za-z]\w*"#]
    static let objcLookupTokens: [String] = [#"\bNSClassFromString\b"#, #"\bNSSelectorFromString\b"#, #"\bSelector\b"#,
                                             #"\bclassNamed\b"#, #"\bNSProtocolFromString\b"#]

    /// The lookup ban alone.
    static func objcLookupFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for token in objcLookupTokens {
            failures += appSiteFailures(token, in: sources, allowed: [:],
                                        rule: "nothing looks up a class, a selector or a protocol by name — a string reaches what no pinned word names")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// Both ObjC bans: the runtime's C API, then lookup by name.
    static func objcRuntimeFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for token in objcRuntimeTokens {
            failures += appSiteFailures(token, in: sources, allowed: [:],
                                        rule: "nothing calls the ObjC runtime's C API — its ivar reader ignores every redaction")
        }
        failures += objcLookupFailures(sources)
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// The round-2 re-check's F-D, its canaries: N10b and N10x's model-side
    /// chain, verbatim. Lock 7 catches each, and by the ObjC runtime ban
    /// alone: its other rules miss both, the gap. Each family bites alone,
    /// and N10b's four reader names match in every scan copy of its text.
    /// AMENDED (round 3, F-F; renamed from `nothingReachesTheObjCRuntime`,
    /// which claimed more than the bans stop): S5 and S4b, verbatim, each
    /// caught within lock 7 by the lookup ban alone; each lookup word bites
    /// its own probe alone; S5's lookups match in every scan copy.
    @Test func nothingCallsTheObjCRuntimeOrLooksUpByName() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.objcRuntimeFailures(sources).isEmpty, "\(Self.objcRuntimeFailures(sources))")
        let sender = "CloudKitMessageSender.swift"
        let model = "MenuStateModel.swift"
        #expect(!Self.text(sender, in: sources).isEmpty && !Self.text(model, in: sources).isEmpty, "vacuity: both files are in the scan")
        // The re-check's texts (its gapplant.py), verbatim.
        let n10b: String = "\nextension LivePairingRecordDatabase {\n    func zz(_ i: CKRecord.ID) {\n        var n: UInt32 = 0\n"
            + "        guard let list = class_copyIvarList(object_getClass(self), &n) else { return }\n        defer { free(list) }\n"
            + "        for k in 0..<Int(n) where ivar_getName(list[k]).map({ String(cString: $0) }) == \"data\" + \"base\" {\n"
            + "            (object_getIvar(self, list[k]) as? CKDatabase)?.fetch(withRecordID: i) { _, _ in }\n        }\n    }\n}\n"
        let n10xChain: [String] = [
            "\nextension MenuStateModel {\n    func zzIvarChain(_ name: String) {\n        guard let pairing else { return }\n",
            "        func get(_ o: AnyObject, _ label: String) -> AnyObject? {\n            var n: UInt32 = 0\n",
            "            guard let list = class_copyIvarList(object_getClass(o), &n) else { return nil }\n            defer { free(list) }\n",
            "            for k in 0..<Int(n) where ivar_getName(list[k]).map({ String(cString: $0) }) == label { return object_getIvar(o, list[k]) as AnyObject? }\n",
            "            return nil\n        }\n",
            "        zzUseDatabase(get(pairing, \"source\").flatMap { get($0, \"live\") }.flatMap { get($0, \"data\" + \"base\") }, name)\n    }\n}\n",
        ]
        let n10x: String = n10xChain.joined()
        let lookup: String = "\nlet zz: AnyClass? = NSClassFromString(\"zz\")\n"
        let mutants: [(String, Sources)] = [
            ("N10b: a live database's own ivars walked to its private database", Self.mutate(sources, sender) { $0 + n10b }),
            ("N10x: pairing, source, live, database walked from the model", Self.mutate(sources, model) { $0 + n10x }),
            ("a class looked up by name, in the seam", Self.mutate(sources, ApprovalChannelStructureTests.seamFile) { $0 + lookup }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            let caught = Self.objcRuntimeFailures(mutant)
            #expect(!caught.isEmpty, "canary '\(name)' was NOT caught")
            // Within lock 7, the new ban alone: every other rule misses it.
            #expect(Self.reflectionFailures(mutant) == caught, "canary '\(name)': another lock 7 rule fired")
        }
        // Each family bites, through the lock's own engine (and only its own
        // pattern).
        let families: [String] = ["class_copyIvarList(c, &n)", "object_getIvar(o, i)", "ivar_getName(i)", "method_getImplementation(m)",
                                  "property_getName(p)", "protocol_copyPropertyList(p, &n)", "sel_registerName(s)",
                                  "imp_implementationWithBlock(b)", "objc_getAssociatedObject(o, k)"]
        for probe in families {
            #expect(ApprovalRecordPathStructureTests.hits(Self.objcRuntimeTokens[0], in: probe), "'\(probe)' was NOT caught")
            #expect(Self.objcLookupTokens.allSatisfy { !ApprovalRecordPathStructureTests.hits($0, in: probe) })
        }
        // N10b's four reader names, in every scan copy of its exact text.
        let copies: [String] = [n10b, n10b.replacingOccurrences(of: "`", with: ""), LidGuardStructureTests.cleaned(n10b)]
        let readers: [String] = ["class_copyIvarList", "object_getClass", "ivar_getName", "object_getIvar"]
        for copy in copies {
            #expect(ApprovalRecordPathStructureTests.matches(Self.objcRuntimeTokens[0], in: copy) == readers)
        }
        // Round 3's F-F: S5 (a container built from a looked-up class and
        // selector, in the model, with no CloudKit import) and S4b (a request
        // sent by a looked-up selector), verbatim. Within lock 7, the lookup
        // ban alone: the C API ban and every other rule miss both, the gap.
        let roundThree: [(String, Sources)] = [
            ("S5: a container built and asked by looked-up names", Self.mutate(sources, model) { $0 + PhoneTransportStructureTests.s5Model }),
            ("S4b: a request sent by a looked-up selector", Self.mutate(sources, model) { $0 + PhoneTransportStructureTests.s4bModel }),
        ]
        for (name, mutant) in roundThree {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            let caught: [String] = Self.objcLookupFailures(mutant)
            #expect(!caught.isEmpty, "canary '\(name)' was NOT caught")
            #expect(Self.reflectionFailures(mutant) == caught, "canary '\(name)': another lock 7 rule fired")
        }
        // Each lookup word bites its own probe alone, through the lock's own
        // engine (and the C API ban none of them).
        let lookups: [String] = ["NSClassFromString(n)", "NSSelectorFromString(s)", "Selector((\"zz\"))", "b.classNamed(n)",
                                 "NSProtocolFromString(n)"]
        #expect(lookups.count == Self.objcLookupTokens.count)
        for (i, token) in Self.objcLookupTokens.enumerated() {
            for (j, probe) in lookups.enumerated() {
                #expect(ApprovalRecordPathStructureTests.hits(token, in: probe) == (i == j), "'\(token)' against '\(probe)'")
            }
        }
        #expect(lookups.allSatisfy { !ApprovalRecordPathStructureTests.hits(Self.objcRuntimeTokens[0], in: $0) })
        // S5's lookups, in every scan copy of its exact text.
        let s5: String = PhoneTransportStructureTests.s5Model
        let s5Copies: [String] = [s5, s5.replacingOccurrences(of: "`", with: ""), LidGuardStructureTests.cleaned(s5)]
        for copy in s5Copies {
            #expect(ApprovalRecordPathStructureTests.matches(Self.objcLookupTokens[3], in: copy) == ["classNamed"])
            #expect(ApprovalRecordPathStructureTests.matches(Self.objcLookupTokens[1], in: copy)
                    == ["NSSelectorFromString", "NSSelectorFromString"])
        }
        // Over-match controls: words that only contain the banned ones, the
        // ObjC attributes, Swift's own `class` and `protocol`, a `#selector`
        // and its argument label, and a whole-line comment naming the lookups.
        let near: String = "\nlet zzclass_x = 1, isObject_y = 2, Ivar_z = 3, objcName = 4, selector = 5, method = 6"
            + "\n@objc protocol ZZP {}\nfinal class ZZC: NSObject { @objc func zz() {} }\nlet zzNSClassFromStringCount = 7"
            + "\nlet zzSelector = #selector(ZZC.zz), Selectors = 8, isClassNamed = 9, classNamedCount = 10, zzNSSelectorFromString = 11"
            + "\nfunc zz(_ c: NotificationCenter, _ o: ZZC) { c.addObserver(o, selector: #selector(ZZC.zz), name: nil, object: nil) }"
            + LidGuardStructureTests.codeOnly("\n/// never NSSelectorFromString(s), never Selector(\"zz\"), never classNamed(_:)")
        #expect(Self.reflectionFailures(Self.mutate(sources, model) { $0 + near }).isEmpty)
    }

    @Test func nothingReflectsAndTheCodeNeverPrints() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.reflectionFailures(sources).isEmpty, "\(Self.reflectionFailures(sources))")
        // Every redaction row is read: the 20 pinned, then two for each of
        // the seven reply values. AMENDED (#395, deliberate): 30, with a
        // round's answer (was: 28, for six). AMENDED (#420, deliberate): 34,
        // with the alert name's four rows (was: 30, with 16 pinned).
        #expect(Self.redactions.count == 34, "\(Self.redactions.count) redaction rows")
        let model = "MenuStateModel.swift"
        let hintAnchor = "                    .accessibilityFocused($titleFocused)\n"
        // The delta check's MN1, as planted (both halves, each alone too).
        let mn1Reflect = "\nextension MenuStateModel {\n    func zzReflectWrite(_ p: PairedPhone) -> Bool {\n"
            + "        guard let pairing, let item = Mirror(reflecting: pairing).descendant(\"keys\", \"items\") as? any TopicStore else { return false }\n"
            + "        return item.write(PairedKeyStore.text(of: p))\n    }\n}\n"
        let mn1Hint = hintAnchor + "                    .accessibilityHint(Text(verbatim: String(describing: content)))\n"
        #expect(Self.text(Self.sheetFile, in: sources).contains(hintAnchor), "vacuity: MN1's hint plants on the title")
        let mutants: [(String, Sources)] = [
            ("MN1 as planted", Self.mutate(Self.mutate(sources, model) { $0 + mn1Reflect }, Self.sheetFile) {
                $0.replacingOccurrences(of: hintAnchor, with: mn1Hint) }),
            ("MN1's Mirror route alone", Self.mutate(sources, model) { $0 + mn1Reflect }),
            ("a module-qualified Mirror", Self.mutate(sources, model) { $0 + "\nfunc zz(_ x: Any) -> Int { Swift.Mirror(reflecting: x).children.count }" }),
            ("a backticked Mirror", Self.mutate(sources, model) { $0 + "\nfunc zz(_ x: Any) -> Int { `Mirror`(reflecting: x).children.count }" }),
            ("an aliased Mirror", Self.mutate(sources, "NapCatApp.swift") { $0 + "\ntypealias ZZ = Mirror" }),
            ("the runtime's field reader", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ t: Any.Type) { _ = _forEachField(of: t, options: []) { _, _, _, _ in true } }" }),
            ("a reflection in another target", Self.mutate(sources, "SeamSocket.swift") { $0 + "\nfunc zz(_ x: Any) { _ = Mirror(reflecting: x) }" }),
            ("another type's mirror, exposing the code", Self.mutate(sources, Self.controllerFile) {
                $0 + "\nextension PairingController: CustomReflectable {\n    var customMirror: Mirror { Mirror(self, children: [\"code\": state.qrPayload as Any]) }\n}" }),
            // (b): a redaction dropped, bent, or given children.
            ("the content's redaction dropped", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "extension PairingSheetContent" + Self.conformance,
                                        with: "extension PairingSheetContent: CustomDebugStringConvertible, CustomReflectable {") }),
            ("the content described by its payload", Self.mutate(sources, Self.sheetFile) {
                $0.replacingOccurrences(of: "var description: String { \"PairingSheetContent(redacted)\" }",
                                        with: "var description: String { qrPayload ?? \"\" }") }),
            ("the state's mirror given its parts", Self.mutate(sources, Self.ceremonyFile) {
                $0.replacingOccurrences(of: "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }",
                                        with: "var customMirror: Mirror { Mirror(reflecting: self) }") }),
            ("the event's debug description its default", Self.mutate(sources, Self.ceremonyFile) {
                $0.replacingOccurrences(of: "extension PairingEvent" + Self.conformance,
                                        with: "extension PairingEvent: CustomStringConvertible, CustomReflectable {")
                    .replacingOccurrences(of: "    var debugDescription: String { description }\n    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }",
                                          with: "    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }") }),
            ("a second description in the sheet", Self.mutate(sources, Self.sheetFile) {
                $0 + "\nextension PairingCodeText: CustomStringConvertible {\n    nonisolated var description: String { \"x\" }\n}" }),
            // (c): the QR view named elsewhere.
            ("a second QR view", Self.mutate(sources, "MenuContentView.swift") { $0 + "\nlet zz = QRCodeView(payload: \"x\")" }),
            ("the QR's image drawn elsewhere", Self.mutate(sources, model) { $0 + "\nlet zz = QRCodeView.image(\"x\")" }),
            ("an aliased QR view", Self.mutate(sources, Self.sheetFile) { $0 + "\ntypealias ZZ = QRCodeView" }),
        ]
        // The C1.5 security review's R1: its RP1 (MN1 by another spelling: no
        // `Mirror` named) and its Optional-wrapper variant, as planted; the
        // banned words each alone; and each new redaction dropped or given
        // its parts.
        let rp1 = "\nextension MenuStateModel {\n    func zzSecRevReflectWrite(_ p: PairedPhone) -> Bool {\n"
            + "        guard let pairing, let item = [pairing].customMirror.descendant(0, \"keys\", \"items\") as? any TopicStore else { return false }\n"
            + "        return item.write(PairedKeyStore.text(of: p))\n    }\n}\n"
        let rp1Optional = "\nextension MenuStateModel {\n"
            + "    func zzA3() -> Any? { Optional(pairing).customMirror.descendant(\"some\", \"some\", \"keys\", \"items\") }\n}\n"
        let r1: [(String, Sources)] = [
            ("RP1: the slot written by customMirror.descendant", Self.mutate(sources, model) { $0 + rp1 }),
            ("RP1 through an Optional wrapper", Self.mutate(sources, model) { $0 + rp1Optional }),
            ("a mirror read, nothing walked", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ x: [PairingController]) -> Int { x.customMirror.children.count }" }),
            ("a field reader by a longer name", Self.mutate(sources, model) {
                $0 + "\nfunc zz<T>(_ t: T.Type) { _ = _forEachFieldWithKeyPath(of: t, options: .classType) { _, _ in true } }" }),
            ("the controller's redaction dropped", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: Self.controllerDeclaration, with: "final class PairingController: ObservableObject {") }),
            ("the controller's mirror given the slot", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "Mirror(self, children: [], displayStyle: .class)",
                                        with: "Mirror(self, children: [\"keys\": keys], displayStyle: .class)") }),
            ("the controller described by its state", Self.mutate(sources, Self.controllerFile) {
                $0.replacingOccurrences(of: "nonisolated var description: String { \"pairing (redacted)\" }",
                                        with: "nonisolated var description: String { \"pairing\" }") }),
            ("the slot's redaction dropped", Self.mutate(sources, Self.slotFile) {
                $0.replacingOccurrences(of: "extension PairedKeyStore" + Self.conformance,
                                        with: "extension PairedKeyStore: CustomStringConvertible, CustomDebugStringConvertible {")
                    .replacingOccurrences(of: "    var debugDescription: String { description }\n    " + Self.structMirror + "\n",
                                          with: "    var debugDescription: String { description }\n") }),
            ("the store's mirror given its calls", Self.mutate(sources, Self.storeFile) {
                $0.replacingOccurrences(of: Self.structMirror,
                                        with: "var customMirror: Mirror { Mirror(self, children: [\"calls\": calls], displayStyle: .struct) }") }),
            ("another type's mirror in another file", Self.mutate(sources, "LidGuardController.swift") {
                $0 + "\nextension LidGuardController: CustomReflectable {\n    var customMirror: Mirror { Mirror(self, children: []) }\n}" }),
        ]
        // The C1.5 security review's R5: its RP5 (the QR rendered off screen
        // by a second sheet view), as planted; the probe's second sheet view
        // in a hosting view; and each capture door alone.
        let rp5 = "\nextension MenuStateModel {\n    func zzSecRevRender() -> NSImage? {\n        guard let pairing else { return nil }\n"
            + "        return ImageRenderer(content: PairingSheetView(pairing: pairing)).nsImage\n    }\n}\n"
        let r5: [(String, Sources)] = [
            ("RP5: the sheet rendered off screen", Self.mutate(sources, model) { $0 + rp5 }),
            ("a second sheet view in a hosting view", Self.mutate(sources, model) {
                $0 + "\nextension MenuStateModel {\n    func zzC5() -> NSView? { pairing.map { NSHostingView(rootView: PairingSheetView(pairing: $0)) } }\n}\n" }),
            ("an unapplied sheet view", Self.mutate(sources, "SettingsWindowController.swift") { $0 + "\nlet zz = PairingSheetView.init" }),
            ("the window's view cached to a bitmap", Self.mutate(sources, "SettingsWindowController.swift") {
                $0 + "\nfunc zz(_ v: NSView) -> NSBitmapImageRep? {\n    guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }\n"
                    + "    v.cacheDisplay(in: v.bounds, to: r)\n    return r\n}" }),
            ("the window's view as a PDF", Self.mutate(sources, "SettingsWindowController.swift") {
                $0 + "\nfunc zz(_ v: NSView) -> Data { v.dataWithPDF(inside: v.bounds) }" }),
            ("the screen captured", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet zz = CGWindowListCreateImage(.null, .optionOnScreenOnly, kCGNullWindowID, [])" }),
        ]
        for (name, mutant) in mutants + r1 + r5 {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.reflectionFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Each R1/R5 word bites through the lock's own engine, alone.
        let captureProbes: [String] = ["ImageRenderer(content: v)", "v.cacheDisplay(in: r, to: b)", "v.bitmapImageRepForCachingDisplay(in: r)",
                                       "v.dataWithPDF(inside: r)", "v.dataWithEPS(inside: r)", "CGWindowListCreateImageFromArray(r, a, o)",
                                       "CGDisplayCreateImage(d)", "SCScreenshotManager.captureImage"]
        var probes: [(String, String)] = [(Self.reflectionPattern, "x.descendant(0)"), (Self.reflectionPattern, "_forEachFieldWithKeyPath(of: t)"),
                                          (#"\bcustomMirror\b"#, "[p].customMirror")]
        probes += zip(Self.offscreenCaptureTokens, captureProbes).map { ($0, $1) }
        #expect(probes.count == 3 + Self.offscreenCaptureTokens.count)
        for (pattern, probe) in probes {
            #expect(ApprovalRecordPathStructureTests.hits(pattern, in: probe), "'\(pattern)' does not match '\(probe)'")
        }
        // R1's canary that names neither `Mirror` nor `descendant` is caught
        // by the customMirror pin alone; R5's hosting view by the sheet
        // view's pin alone.
        #expect(Self.appSiteFailures(Self.reflectionPattern, in: r1[2].1, allowed: Self.mirrorSites, rule: "").isEmpty)
        #expect(!Self.appSiteFailures(#"\bcustomMirror\b"#, in: r1[2].1, allowed: Self.customMirrorSites, rule: "").isEmpty)
        #expect(Self.offscreenCaptureTokens.allSatisfy { Self.appSiteFailures($0, in: r5[1].1, allowed: [:], rule: "").isEmpty })
        #expect(!Self.appSiteFailures(#"\bPairingSheetView\b"#, in: r5[1].1, allowed: Self.sheetViewSites, rule: "").isEmpty)
        // Over-match controls: the stay-awake mirror's names (other words,
        // shipped today), words that only contain the banned ones, and a
        // whole-line comment naming the shapes.
        #expect(Self.text("NapCatApp.swift", in: sources).contains("stayAwakeMirror: sleepController.observedMirror"),
                "vacuity: the stay-awake mirror is in the scan")
        #expect(Self.reflectionFailures(Self.mutate(sources, model) {
            $0 + "\nlet zzObservedStayAwakeMirror = 1, stayAwakeMirror = 2, observedMirror = 3, Mirrors = 4, reflected = 5"
                + "\nlet zzQRCodeViews = 6, isQRCodeView = 7"
                // R1/R5: words that only contain the new ones.
                + "\nlet zzCustomMirrors = 8, customMirrorCount = 9, descendants = 10, isDescendant = 11, forEachFieldName = 12"
                + "\nlet zzPairingSheetViews = 13, imageRendererName = 14, cacheDisplayed = 15, dataWithPDFCount = 16"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never Mirror(reflecting:), never QRCodeView(payload:) here"
                    + "\n/// never [pairing].customMirror.descendant(0, \"keys\"), never _forEachFieldWithKeyPath"
                    + "\n/// never ImageRenderer(content: PairingSheetView(pairing: p)), never cacheDisplay(in:to:)")
        }).isEmpty)
    }

    /// The C1.5 security delta re-check's F-A, its canaries: G1b, verbatim
    /// (the runtime's field reader declared by `@_silgen_name`, the fields
    /// read by `T.self`), and the re-check's first spelling, by `type(of:)`
    /// (caught before by lock 6's dynamic-type rule alone, an unrelated
    /// one). Lock 7 catches each, and by the new ban alone: its other rules
    /// miss both, the gap the re-check found. Each word bites alone, and
    /// G1b's entry points match in every scan copy.
    @Test func nothingDeclaresARuntimeEntryPoint() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.runtimeEntryFailures(sources).isEmpty, "\(Self.runtimeEntryFailures(sources))")
        let model = "MenuStateModel.swift"
        // The two declarations both spellings open with, as planted.
        let entryPoints: [String] = [
            "\ntypealias ZZFree = @convention(c) (UnsafePointer<CChar>?) -> Void\n",
            "@_silgen_name(\"swift_reflectionMirror_count\") func zzN<T>(_: T, type: Any.Type) -> Int\n",
            "@_silgen_name(\"swift_reflectionMirror_subscript\") func zzC<T>(of: T, type: Any.Type, index: Int, ",
            "outName: UnsafeMutablePointer<UnsafePointer<CChar>?>, outFreeFunc: UnsafeMutablePointer<ZZFree?>) -> Any\n",
        ]
        let itemRead: String = "let item = zzField(keys, \"items\") as? any TopicStore else { return false }\n"
        let g1bGuard: String = "        guard let pairing, let keys = zzField(pairing, \"keys\") as? PairedKeyStore, " + itemRead
        let typeOfGuard: String = "        guard let pairing, let keys = zzField(pairing, \"keys\"), " + itemRead
        let g1bReader: [String] = [
            "func zzField<T>(_ v: T, _ label: String) -> Any? {\n    for i in 0..<zzN(v, type: T.self) {\n",
            "        var n: UnsafePointer<CChar>?\n        var f: ZZFree?\n",
            "        let c = zzC(of: v, type: T.self, index: i, outName: &n, outFreeFunc: &f)\n",
            "        let name = n.map { String(cString: $0) }\n        f?(n)\n        if name == label { return c }\n    }\n    return nil\n}\n",
            "extension MenuStateModel {\n    func zzSilgenWrite(_ p: PairedPhone) -> Bool {\n",
            g1bGuard,
            "        return item.write(PairedKeyStore.text(of: p))\n    }\n}\n",
        ]
        let typeOfReader: [String] = [
            "func zzField(_ v: Any, _ label: String) -> Any? {\n    for i in 0..<zzN(v, type: type(of: v)) {\n",
            "        var n: UnsafePointer<CChar>?\n        var f: ZZFree?\n",
            "        let c = zzC(of: v, type: type(of: v), index: i, outName: &n, outFreeFunc: &f)\n",
            "        let name = n.map { String(cString: $0) }\n        f?(n)\n        if name == label { return c }\n    }\n    return nil\n}\n",
            "extension MenuStateModel {\n    func zzSilgenWrite(_ p: PairedPhone) -> Bool {\n",
            typeOfGuard,
            "        return item.write(PairedKeyStore.text(of: p))\n    }\n}\n",
        ]
        let head: String = entryPoints.joined()
        let g1b: String = head + g1bReader.joined()
        let typeOf: String = head + typeOfReader.joined()
        let seamReader: String = "\n@_silgen_name(\"swift_reflectionMirror_count\") func zzN<T>(_: T, type: Any.Type) -> Int\n"
        let wireExtern: String = "\n@_extern(c, \"zz_reader\") func zzReader() -> Int\n"
        let mutants: [(String, Sources)] = [
            ("G1b: the slot written through the runtime's field reader, by T.self", Self.mutate(sources, model) { $0 + g1b }),
            ("G1b's first spelling, by type(of:)", Self.mutate(sources, model) { $0 + typeOf }),
            ("the reader declared in another target", Self.mutate(sources, ApprovalChannelStructureTests.seamFile) { $0 + seamReader }),
            ("an entry point by @_extern, in the wire", Self.mutate(sources, "AlertWire.swift") { $0 + wireExtern }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            let caught = Self.runtimeEntryFailures(mutant)
            #expect(!caught.isEmpty, "canary '\(name)' was NOT caught")
            // Within lock 7, the new ban alone: every other rule misses it.
            #expect(Self.reflectionFailures(mutant) == caught, "canary '\(name)': another lock 7 rule fired")
        }
        // Each word bites alone, through the lock's own engine (and only
        // its own probe).
        let probes: [String] = ["@_silgen_name(\"zz\") func zz()", "@_extern(c, \"zz\") func zz()",
                                "let zz = \"swift_reflectionMirror_subscript\""]
        #expect(probes.count == Self.runtimeEntryTokens.count)
        for (i, token) in Self.runtimeEntryTokens.enumerated() {
            for (j, probe) in probes.enumerated() {
                #expect(ApprovalRecordPathStructureTests.hits(token, in: probe) == (i == j), "'\(token)' against '\(probe)'")
            }
        }
        // G1b's two entry points, in every scan copy of its exact text.
        let copies: [String] = [g1b, g1b.replacingOccurrences(of: "`", with: ""), LidGuardStructureTests.cleaned(g1b)]
        let attributes: [String] = ["_silgen_name", "_silgen_name"]
        let names: [String] = ["swift_reflectionMirror_count", "swift_reflectionMirror_subscript"]
        for copy in copies {
            #expect(ApprovalRecordPathStructureTests.matches(Self.runtimeEntryTokens[0], in: copy) == attributes)
            #expect(ApprovalRecordPathStructureTests.matches(Self.runtimeEntryTokens[2], in: copy) == names)
        }
        // Over-match controls: words that only contain the banned ones.
        let near: String = "\nlet zzSilgenName = 1, silgen_name = 2, _external = 3, extern = 4, swift_reflection = 5, reflectionMirror = 6"
        #expect(Self.reflectionFailures(Self.mutate(sources, model) { $0 + near }).isEmpty)
    }

    // MARK: - 8. Unpair: after the owner's confirmation, or as Try Again (#240)

    /// The slot's deletion is reached by the controller's Unpair and Try
    /// Again alone, and those by the owner's confirmed alert and by the
    /// Settings button, through the model, alone. Try Again runs only while
    /// the pane shows a refusal (so a late click never unpairs a phone
    /// paired since). Every Unpair runs the kill switch, whatever the
    /// deletion comes to.
    ///
    /// AMENDED (#247): the refusal is no flag of the controller's any more:
    /// it is the slot's outstanding-Unpair record, written by the slot's
    /// Unpair alone, before the deletion, and removed only after a deletion
    /// that went through, a key written, or (below) Try Again finding the
    /// item gone.
    ///
    /// AMENDED (#247): every Unpair runs the kill switch FIRST, before the
    /// slot is asked for anything.
    ///
    /// AMENDED (#247): Try Again runs the kill switch first too, then the
    /// slot's own Try Again, which deletes only an item its record holds.
    ///
    /// Every `unpair`, `retryUnpair` and `removeRecorded` is pinned as a
    /// whole word, so a reference taken unapplied (`let go = p.unpair`, then
    /// `go()`) is off the list as well as a call; the word's other lines are
    /// the alert's Unpair button, a local of that name. Every mention of the
    /// record (`unpairs`) is pinned too, in every file, so no write or
    /// removal of it escapes however it is spelled; behind a dot it is the
    /// slot's init's alone. The bodies that order the kill switch, the record
    /// and the deletion are pinned whole, and so is the model's Try Again, so
    /// its call cannot move into `refresh()`.
    static let unpairSites: [String: [String: Int]] = [
        slotFile: ["func unpair() -> Bool {": 1],
        controllerFile: ["func unpair() {": 1, "let gone = keys.unpair()": 1],
        "MenuContentView.swift": ["pairing?.unpair()": 1,
                                  "let unpair = alert.addButton(withTitle: MenuStateModel.unpairAlertConfirm)": 1,
                                  "unpair.hasDestructiveAction = true": 1, "unpair.keyEquivalent = \"\"": 1],
        "MenuStateModel.swift": ["func unpair() { requestUnpair?() }": 1],
        "SettingsPanes.swift": ["Button(MenuStateModel.unpairButtonTitle) { model.unpair() }": 1],
        // #247: two string literals, the record's header and its file's name.
        "UnpairRecord.swift": [#"static let header = "napcat-unpair-v1""#: 1, #"static let fileName = "unpair-outstanding""#: 1],
    ]
    static let retrySites: [String: [String: Int]] = [
        slotFile: ["func retryUnpair() -> Bool {": 1],
        controllerFile: ["func retryUnpair() {": 1, "let gone = keys.retryUnpair()": 1],
        "MenuStateModel.swift": ["func retryUnpair() {": 1, "pairing?.retryUnpair()": 1],
        "SettingsPanes.swift": ["Button(MenuStateModel.unpairRetryButtonTitle) { model.retryUnpair() }": 1],
    ]
    /// Every mention of `unpairFailed` not behind a dot: the audit's case and
    /// the pane's (AMENDED, #247: no flag of that name is left).
    static let refusalSites: [String: [String: Int]] = [
        ceremonyFile: ["case unpairFailed": 1],
        controllerFile: ["case unpairFailed": 1],
    ]
    /// Every mention of `unpairFailed` behind a dot in the controller: the
    /// pane's case, from the slot's reading, and the audit's, nothing through
    /// `self` or a key path. AMENDED (#268): the pane's case reads the
    /// record's standing too, and is `unpairUnrecorded` while the Mac has
    /// accepted neither write. AMENDED (#343): the standing is the slot's,
    /// so the case is `unpairUnrecorded` while the Mac has accepted neither
    /// the removal of the live marker nor the write of the record's file.
    static let paneStateLine: String =
        "case .unpairOutstanding: return keys.unpairStanding == .unrecorded ? .unpairUnrecorded : .unpairFailed"
    static let refusalMemberSites: [String: [String: Int]] = [
        controllerFile: [paneStateLine: 1, "audit(gone ? .unpaired : .unpairFailed)": 2],
    ]
    /// #247: every mention of the record, in every file — the slot's member
    /// and init, its read's reading (taken before the item is read), Unpair's
    /// record, Try Again's check, its removals (after a key written, after
    /// Try Again found the item gone, after a deletion) — and the app's
    /// wiring, which hands the real one in. AMENDED (#268): and the slot's
    /// two new uses, one each — the record's standing (no I/O) and its try
    /// again of the writes this run still owes.
    /// AMENDED (#339): the init takes the live marker too, and the slot's
    /// try again spans its lines (its body is pinned whole, lock 12).
    /// AMENDED (#343): the slot's standing spans its lines, its one read of
    /// the record's standing on a line of its own (its body is pinned
    /// whole, lock 11). AMENDED (#355, deliberate): the signer's read takes
    /// the record's reading first, as `read()` does (pinned whole, lock 13).
    static let recordSites: [String: [String: Int]] = [
        slotFile: ["private let unpairs: UnpairRecord": 1, slotInitLine: 1,
                   "self.unpairs = unpairs": 2, "let outstanding = unpairs.reading()": 2,
                   "unpairs.record(items.read())": 1, "guard unpairs.holds(items.read()) else {": 1, "unpairs.clear()": 3,
                   "let standing = unpairs.standing": 1,
                   "unpairs.writeOwed()": 1],
        "NapCatApp.swift": [wiringLine: 1],
    ]
    static let recordMemberSites: [String: [String: Int]] = [slotFile: ["self.unpairs = unpairs": 1]]
    static let removalSites: [String: [String: Int]] = [
        slotFile: ["return removeRecorded()": 2, "private func removeRecorded() -> Bool {": 1],
    ]
    static let unpairBody = "func unpair() { killSwitch() let gone = keys.unpair() audit(gone ? .unpaired : .unpairFailed) refreshPaired() }"
    static let retryBody = "func retryUnpair() { guard paired == .unpairOutstanding else { return } killSwitch()"
        + " let gone = keys.retryUnpair() audit(gone ? .unpaired : .unpairFailed) refreshPaired() }"
    static let modelRetryBody = "func retryUnpair() { pairing?.retryUnpair() refresh() }"
    /// #247: the slot's side, whole — Unpair records the item before the
    /// deletion; Try Again deletes only an item the record holds; the record
    /// goes after a deletion that went through, or a key written. AMENDED
    /// (#339): Unpair removes the live marker first; Try Again removes it
    /// after its guard and before the deletion, never on the branch that
    /// finds the record holds nothing stored; the commit reads the key back,
    /// must find the text written, then writes the marker naming the item as
    /// read back, removes the marker when that write did not count, and
    /// only then lets the record go.
    static let slotUnpairBody = "func unpair() -> Bool { liveMarker.remove() unpairs.record(items.read()) return removeRecorded() }"
    static let slotRetryBody = "func retryUnpair() -> Bool { guard unpairs.holds(items.read()) else { unpairs.clear() return true }"
        + " liveMarker.remove() return removeRecorded() }"
    static let slotRemovalBody = "private func removeRecorded() -> Bool { guard items.delete() else { return false } unpairs.clear()"
        + " return true }"
    /// AMENDED (#355, deliberate): the commit writes the item text built
    /// with the block (refused for a block not made with the phone's Mac key
    /// or outside its bound), reads it back, must find the text written,
    /// and runs the self-test over the block as read back BEFORE the marker
    /// is written; a failed self-test writes no marker. The rest is as it was.
    static let slotCommitBody = slotCommitHead
        + " guard let text = Self.text(of: phone, block: block), items.write(text) else { return false }"
        + " let stored = items.read()"
        + " guard case .found(let readBack) = stored, readBack == text, let kept = Self.pairing(from: readBack)?.block, selfTest(kept) else {"
        + " return false }"
        + " guard liveMarker.mark(naming: stored) else { liveMarker.remove() return false } unpairs.clear() return true }"
    /// #339: every `notLive` not behind a dot is a case's declaration (the
    /// slot's reading, the pane's state, the audit's); behind a dot, the
    /// slot's read alone produces it, the verifier refuses it, the pane
    /// shows it as its own state (a pairing begun from it shows as a first
    /// pairing), the refresh logs it, the audit spells its code and
    /// Settings shows its line, its panel twin and the unreadable item's
    /// rows. So no reading of it is a pairing anywhere.
    /// AMENDED (#355, deliberate): the signer's read produces it too, as a
    /// reading that signs nothing, and the signer names it as its closed
    /// code — no block is handed out for it.
    /// AMENDED (#388, deliberate): the Replies switch's class of refused
    /// signatures names it, at one arm (was: no line there).
    /// AMENDED (#425, deliberate): so does the reading of refusals for the
    /// offers' line, at one arm that tells nothing (was: the class alone).
    static let notLiveSites: [String: [String: Int]] = [
        ReplyLinkHostStructureTests.switchFile: [notLiveRefusalLine: 1, notLiveReportLine: 1],
        slotFile: ["case notLive": 1, "return PairingLiveMarker.names(marker, held) ? .paired(phone) : .notLive": 1,
                   signerReadLine: 1],
        signerFile: ["case notLive": 1, "case .notLive: return .notLive": 2],
        // AMENDED (the extraction of `PairedSignature`): the verifier
        // refuses it through the paired-key check, which reads it as no key.
        ApprovalRecordPathStructureTests.signatureFile: ["case .notPaired, .unreadable, .unpairOutstanding, .notLive: nil": 1],
        ceremonyFile: ["case notLive": 1, #"case .notLive: return "pairing.notLive""#: 2],
        controllerFile: ["case notLive": 1, notLivePaneLine: 2, "if read == .notLive { audit(.notLive) }": 2],
        "SettingsContent.swift": ["case .notLive: return PanelLine(text: pairingNotLiveLine, severity: .warning)": 1,
                                  "case .notLive: return PanelLine(text: pairingNotLivePanelLine, severity: line.severity)": 1,
                                  "case .unreadable, .notLive:": 1],
    ]
    /// #388: the class of refused signatures' arm.
    static let notLiveRefusalLine = "case .notLive: true"
    /// #425: and the arm of the reading for the offers' line.
    static let notLiveReportLine = "case .notLive: nil"
    /// #339: the pane's arm for a stored key no live marker names.
    static let notLivePaneLine = "case .notLive: return running ? .pairing : .notLive"
    /// #355: the signer's read's arm: the block on `.paired` alone.
    /// AMENDED (#371, deliberate): with the paired phone the same item read
    /// holds (its two public keys, for a reply message's pairing digest).
    static let signerReadLine = "return PairingLiveMarker.names(marker, held) ? .paired(pairing.block, pairing.phone) : .unsigned(.notLive)"

    static func unpairFailures(_ sources: Sources) -> [String] {
        let controller = text(controllerFile, in: sources)
        guard controller.contains("final class PairingController") else { return ["the controller is missing — the Unpair lock would be vacuous"] }
        let model = text("MenuStateModel.swift", in: sources)
        guard model.contains("final class MenuStateModel") else { return ["the model is missing — the Unpair lock would be vacuous"] }
        let slot = text(slotFile, in: sources)
        guard slot.contains("struct PairedKeyStore") else { return ["the slot is missing — the Unpair lock would be vacuous"] }
        var failures = appSiteFailures(#"\bunpair\b"#, in: sources, allowed: unpairSites,
                                       rule: "the slot is deleted by Unpair and Try Again alone, run by the confirmed alert and the button alone")
        failures += appSiteFailures(#"\bretryUnpair\b"#, in: sources, allowed: retrySites,
                                    rule: "Try Again is the Settings button's, through the model, to the controller")
        failures += appSiteFailures(#"(?<!\.)\bunpairFailed\b"#, in: sources, allowed: refusalSites,
                                    rule: "the refusal is the slot's record, no flag: the audit's and the pane's cases alone")
        failures += appSiteFailures(#"\.\s*unpairFailed\b"#, in: sources.filter { $0.name == controllerFile },
                                    allowed: refusalMemberSites,
                                    rule: "the controller names the refusal behind a dot as the pane's case, from the slot's reading, and the audit's alone")
        failures += appSiteFailures(#"\bunpairs\b"#, in: sources, allowed: recordSites,
                                    rule: "the record is written by Unpair before the deletion, and goes after a deletion, a key written or "
                                        + "Try Again finding the item gone, alone")
        failures += appSiteFailures(#"\.\s*unpairs\b"#, in: sources, allowed: recordMemberSites,
                                    rule: "nothing reaches the record through a member access or a key path but the slot's init")
        failures += appSiteFailures(#"\bremoveRecorded\b"#, in: sources, allowed: removalSites,
                                    rule: "the slot's one removal is reached from its Unpair and its Try Again alone")
        failures += appSiteFailures(#"\bnotLive\b"#, in: sources, allowed: notLiveSites,
                                    rule: "a stored key no live marker names is read by the slot alone and is no pairing anywhere: "
                                        + "the verifier refuses it, the pane and Settings show it as its own state")
        for (body, file, what) in [
            (unpairBody, controller, "every Unpair runs the kill switch and the slot's Unpair in their order — exactly as pinned"),
            (retryBody, controller, "Try Again runs only while the pane shows a refusal — exactly as pinned"),
            (modelRetryBody, model, "the model's Try Again calls the controller's, then refreshes — exactly as pinned"),
            (slotUnpairBody, slot, "the slot's Unpair removes the marker, then records the item before the deletion — exactly as pinned"),
            (slotRetryBody, slot, "the slot's Try Again removes the marker and deletes only an item its record holds — exactly as pinned"),
            (slotRemovalBody, slot, "the record goes only after a deletion that went through — exactly as pinned"),
            (slotCommitBody, slot, "the record goes only after a key written, read back and made live — exactly as pinned"),
        ] where ApprovalChannelStructureTests.count(body, in: MenuPanelStructureTests.flat(file)) != 1 {
            failures.append(what)
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func unpairRunsAfterTheConfirmationOrAsTryAgain() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.unpairFailures(sources).isEmpty, "\(Self.unpairFailures(sources))")
        let controller = Self.controllerFile
        let slot = Self.slotFile
        let model = "MenuStateModel.swift"
        // AMENDED (#355): read()'s own item read (the signer's read reads the
        // item on a line of the same text).
        let heldLine = "        let held = items.read()\n        if outstanding.holds(held) { return .unpairOutstanding }\n"
        let killFirst = "        killSwitch()\n        let gone = keys.unpair()\n"
        let retryKillFirst = "        killSwitch()\n        let gone = keys.retryUnpair()\n"
        let recordFirst = "        unpairs.record(items.read())\n        return removeRecorded()\n"
        let removal = "        guard items.delete() else { return false }\n        unpairs.clear()\n"
        let retryCheck = "        guard unpairs.holds(items.read()) else {\n            unpairs.clear()\n            return true\n        }\n"
        let retryCall = "        pairing?.retryUnpair()\n"
        let markerFirst = "        liveMarker.remove()\n        unpairs.record(items.read())\n        return removeRecorded()\n"
        let refreshHead = "    func refresh() {\n"
        let movedRetry = Self.mutate(sources, model) {
            $0.replacingOccurrences(of: retryCall + "        refresh()\n", with: "        refresh()\n")
                .replacingOccurrences(of: refreshHead, with: refreshHead + retryCall)
        }
        let mutants: [(String, Sources)] = [
            ("Try Again without its guard", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "        guard paired == .unpairOutstanding else { return }\n", with: "") }),
            ("Try Again straight to Unpair from the model", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "pairing?.retryUnpair()", with: "pairing?.unpair()") }),
            ("Unpair with no alert, from the model", Self.mutate(sources, model) { $0 + "\nfunc zz(_ p: PairingController?) { p?.unpair() }" }),
            ("the slot deleted from the model", Self.mutate(sources, model) { $0 + "\nfunc zz(_ k: PairedKeyStore) -> Bool { k.unpair() }" }),
            ("a backticked Unpair", Self.mutate(sources, "MenuContentView.swift") { $0 + "\nfunc zz(_ p: PairingController) { p.`unpair`() }" }),
            ("Try Again from the panel", Self.mutate(sources, "MenuPanelView.swift") {
                $0 + "\nstruct ZZ: View { let model: MenuStateModel; var body: some View { Button(\"x\") { model.retryUnpair() } } }" }),
            // #247: the kill switch first.
            ("the deletion before the kill switch", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: killFirst, with: "        let gone = keys.unpair()\n        killSwitch()\n") }),
            ("the kill switch only after a deletion", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: killFirst, with: "        let gone = keys.unpair()\n        if gone { killSwitch() }\n") }),
            // #247: Try Again bound to its record.
            ("Try Again's deletion before its kill switch", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: retryKillFirst, with: "        let gone = keys.retryUnpair()\n        killSwitch()\n") }),
            ("Try Again as a fresh Unpair of what the slot holds now", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: "let gone = keys.retryUnpair()", with: "let gone = keys.unpair()") }),
            ("the slot's Try Again unbound", Self.mutate(sources, slot) { $0.replacingOccurrences(of: retryCheck, with: "") }),
            ("the slot's Try Again rebinding the record", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: retryCheck, with: "        unpairs.record(items.read())\n") }),
            ("the slot's Try Again taken unapplied", Self.mutate(sources, controller) {
                $0 + "\nfunc zz(_ k: PairedKeyStore) -> Bool {\n    let again = k.retryUnpair\n    return again()\n}" }),
            // #247: the record.
            ("the record cleared before the deletion", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: removal, with: "        unpairs.clear()\n        guard items.delete() else { return false }\n") }),
            ("the record written after the deletion", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: recordFirst, with: "        let gone = removeRecorded()\n        unpairs.record(items.read())\n"
                                        + "        return gone\n") }),
            ("the record cleared at a read", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: heldLine, with: heldLine + "        unpairs.clear()\n") }),
            ("the record cleared through self", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: heldLine, with: heldLine + "        self.unpairs.clear()\n") }),
            ("the record reached by key path", Self.mutate(sources, model) { $0 + "\nlet zz = \\PairedKeyStore.unpairs" }),
            ("a record of that name in another file", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ unpairs: UnpairRecord) { unpairs.clear() }" }),
            ("a second road to the removal", Self.mutate(sources, slot) {
                $0 + "\nextension PairedKeyStore { func zz() -> Bool { removeRecorded() } }" }),
            // Unapplied: no call to count, so only the whole word sees them.
            ("an unapplied Unpair", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ p: PairingController) {\n    let go = p.unpair\n    go()\n}" }),
            ("the slot's deletion taken unapplied", Self.mutate(sources, controller) {
                $0 + "\nfunc zz(_ k: PairedKeyStore) -> Bool {\n    let del = k.unpair\n    return del()\n}" }),
            ("the model's Try Again call moved into refresh", movedRetry),
            // #339: the live marker in the slot's Unpair, Try Again and
            // commit; and a not-live reading shown as no pairing at all.
            ("Unpair removes the marker after the record", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: markerFirst, with: recordFirst.replacingOccurrences(of: "        return removeRecorded()\n", with: "")
                                            + "        liveMarker.remove()\n        return removeRecorded()\n") }),
            ("Unpair removes no marker", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: markerFirst, with: recordFirst) }),
            ("Try Again removes no marker", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: retryCheck + "        liveMarker.remove()\n", with: retryCheck) }),
            ("Try Again removes the marker on the nothing-stored branch", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: "            unpairs.clear()\n            return true\n",
                                        with: "            liveMarker.remove()\n            unpairs.clear()\n            return true\n") }),
            ("the commit marks with no read-back", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: "        let stored = items.read()\n", with: "        let stored = TopicStoreRead.found(Self.text(of: phone))\n") }),
            ("the commit counts a marker write that did not count", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: "        guard liveMarker.mark(naming: stored) else {\n            liveMarker.remove()\n            return false\n        }\n",
                                        with: "        _ = liveMarker.mark(naming: stored)\n") }),
            ("no removal after a marker write that did not count", Self.mutate(sources, slot) {
                $0.replacingOccurrences(of: "        guard liveMarker.mark(naming: stored) else {\n            liveMarker.remove()\n",
                                        with: "        guard liveMarker.mark(naming: stored) else {\n") }),
            ("the pane shows a not-live key as never paired", Self.mutate(sources, controller) {
                $0.replacingOccurrences(of: Self.notLivePaneLine, with: "case .notLive: return running ? .pairing : .notPaired") }),
            // #388: the class of refused signatures.
            ("the arm of the class of refused signatures changed", Self.mutate(sources, ReplyLinkHostStructureTests.switchFile) {
                $0.replacingOccurrences(of: Self.notLiveRefusalLine, with: "case .notLive: false") }),
            ("a not-live reading named in the toggle", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nfunc zz(_ r: PairedPhoneRead) -> Bool { r == .notLive }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.unpairFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Vacuity: the lines the canaries plant at, and the move itself (the
        // call gone from Try Again, now first in refresh, its sites unchanged
        // — only the pinned body sees it).
        var anchors: [(String, String)] = [(heldLine, slot), (recordFirst, slot), (removal, slot), (markerFirst, slot)]
        anchors.append((killFirst, controller))
        anchors += [(retryCheck, slot), (retryKillFirst, controller)]
        for (anchor, file) in anchors {
            #expect(ApprovalChannelStructureTests.count(anchor, in: Self.text(file, in: sources)) == 1, "vacuity: \(anchor)")
        }
        let moved = Self.text(model, in: movedRetry)
        #expect(!moved.contains(retryCall + "        refresh()\n") && moved.contains(refreshHead + retryCall))
        #expect(Self.appSiteFailures(#"\bretryUnpair\b"#, in: movedRetry, allowed: Self.retrySites, rule: "").isEmpty)
        // Over-match controls: words that only contain the pinned ones, the
        // pane's own `.unpairFailed`, a comparison, and a whole-line comment
        // naming the shapes.
        #expect(Self.unpairFailures(Self.mutate(sources, model) {
            $0 + "\nlet zzUnpaired = 1, unpairCount = 2, retryUnpairs = 3, isUnpairFailed = 4, unpairsCount = 5, removeRecordedAt = 6,"
                + " notLiveCount = 7, isNotLive = 8, zz = MenuStateModel.unpairAlertConfirm"
                + "\nfunc zz(_ p: PairingPaneState) -> Bool { p == .unpairFailed }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never pairing?.unpair() here, never unpairs.clear()")
        }).isEmpty)
    }

    // MARK: - 9. The real Unpair record is the app wiring's alone (#247)

    /// The outstanding-Unpair record's real file is in the user's approvals
    /// folder. Its two bindings — the file, and the record over it — are
    /// declared in the record's file and named by the app's wiring alone; no
    /// other source builds a record or a record file (a second record would
    /// keep a second copy for the run); and no test file names either
    /// binding (spelled split here), so no test reaches the real folder.
    /// Files are read by their paths from the repository root.
    ///
    /// AMENDED (#268): the real record is built over two stored copies, the
    /// real file and the real copy in the app's own preferences
    /// (`realPreference`). That copy's binding is declared once and named
    /// once, both in the record's file; its store is built at that one
    /// site; and no test file names the binding (spelled split here), so no
    /// test reaches the app's own preferences.
    static let recordPath = "Sources/NapCat/UnpairRecord.swift"
    static let appWiringPath = "Sources/NapCat/NapCatApp.swift"
    static let realRecord = "approvals" + "Folder"
    static let realPreference = "own" + "Preferences"
    static let realRecordLine = "static let " + realRecord + " = UnpairRecord(medium: UnpairRecordFile." + realRecord
        + ", preference: UnpairRecordPreference." + realPreference + ")"
    static let realFileLine = "static let " + realRecord + " = UnpairRecordFile(path: SeamPaths.homeDirectory().map {"
    static let realPreferenceLine = "static let " + realPreference
        + " = UnpairRecordPreference(defaults: .standard, domain: Bundle.main.bundleIdentifier, flush: {"
    static let realRecordSites: [String: [String: Int]] = [
        recordPath: [realRecordLine: 2, realFileLine: 1],
        appWiringPath: [wiringLine: 1],
    ]
    static let realPreferenceSites: [String: [String: Int]] = [recordPath: [realPreferenceLine: 1, realRecordLine: 1]]
    /// AMENDED (#339): and the live marker's file (`realLiveFile`, a second
    /// file store in the record's file) and the real live marker over it
    /// (`realMarker`, in the marker's own file).
    static let recordConstructionSites: [String: [String: Int]] = [
        recordPath: [realRecordLine: 1, realFileLine: 1, realPreferenceLine: 1, realLiveFileLine: 1],
        markerPath: [realMarkerLine: 1]]

    /// #339: the live marker's real file and the real marker, spelled split
    /// so no test file names them. The file's binding is declared once, in
    /// the record's file, built like the record's own file, and named once,
    /// by the real marker's binding; the marker's binding is declared once,
    /// in its own file, and named by the app's wiring alone.
    static let markerPath = "Sources/NapCat/" + markerSourceFile
    static let realMarker = "marker" + "File"
    static let realLiveFile = "pairing" + "Live"
    static let realLiveFileLine = "static let " + realLiveFile + " = UnpairRecordFile(path: SeamPaths.homeDirectory().map {"
    static let realMarkerLine = "static let " + realMarker + " = PairingLiveMarker(medium: UnpairRecordFile." + realLiveFile + ")"
    static let realLiveFileSites: [String: [String: Int]] = [recordPath: [realLiveFileLine: 1], markerPath: [realMarkerLine: 1]]
    static let realMarkerSites: [String: [String: Int]] = [markerPath: [realMarkerLine: 1], appWiringPath: [wiringLine: 1]]

    /// The Swift files of `directories`, by path, comment-stripped or raw.
    static func filesByPath(_ directories: [String], strip: (String) -> String) throws -> Sources {
        let root = LidGuardStructureTests.repoRoot()
        return try directories.flatMap { directory -> Sources in
            let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(directory).path)
                .filter { $0.hasSuffix(".swift") }.sorted()
            return try names.map { name in
                let path = directory + "/" + name
                return (path, strip(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)))
            }
        }
    }

    static func realRecordFailures(sources: Sources, tests: Sources) -> [String] {
        guard sources.contains(where: { $0.name == recordPath }), sources.contains(where: { $0.name == appWiringPath }),
              sources.contains(where: { $0.name == markerPath }), !tests.isEmpty else {
            return ["the record's file, the wiring or the tests are missing — the real-record lock would be vacuous"]
        }
        var failures = appSiteFailures(#"\b"# + realRecord + #"\b"#, in: sources, allowed: realRecordSites,
                                       rule: "the real record and its file are declared in the record's file and named by the app's wiring alone")
        failures += appSiteFailures(#"\b"# + realPreference + #"\b"#, in: sources, allowed: realPreferenceSites,
                                    rule: "the real preferences copy is declared once and named once, by the real record, in its file")
        failures += appSiteFailures(#"\b"# + realLiveFile + #"\b"#, in: sources, allowed: realLiveFileSites,
                                    rule: "the live marker's real file is declared once, in the record's file, and named by the real marker alone")
        failures += appSiteFailures(#"\b"# + realMarker + #"\b"#, in: sources, allowed: realMarkerSites,
                                    rule: "the real live marker is declared once, in its file, and named by the app's wiring alone")
        let construction = ApprovalRecordPathStructureTests.constructionPattern("UnpairRecord") + "|"
            + ApprovalRecordPathStructureTests.constructionPattern("UnpairRecordFile") + "|"
            + ApprovalRecordPathStructureTests.constructionPattern("UnpairRecordPreference") + "|"
            + ApprovalRecordPathStructureTests.constructionPattern("PairingLiveMarker")
        failures += appSiteFailures(construction, in: sources, allowed: recordConstructionSites,
                                    rule: "a record, a record file, a preferences copy and a live marker are built in their own files alone, "
                                        + "as the real ones")
        failures += tests.filter { $0.text.contains(realRecord) }.map { "\($0.name) names the real record — no test reaches the approvals folder" }
        failures += tests.filter { $0.text.contains(realPreference) }
            .map { "\($0.name) names the real preferences copy — no test reaches the app's own preferences" }
        failures += tests.filter { $0.text.contains(realMarker) || $0.text.contains(realLiveFile) }
            .map { "\($0.name) names the real live marker or its file — no test reaches the approvals folder" }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theRealUnpairRecordIsTheAppWiringsAlone() throws {
        let sources = try Self.filesByPath(ApprovalChannelStructureTests.directories, strip: LidGuardStructureTests.codeOnly)
        let tests = try Self.filesByPath(["Tests/NapCatTests"], strip: { $0 })
        #expect(Self.realRecordFailures(sources: sources, tests: tests).isEmpty, "\(Self.realRecordFailures(sources: sources, tests: tests))")
        #expect(tests.contains { $0.name == "Tests/NapCatTests/UnpairRecordTests.swift" }, "vacuity: the record's own tests are read")
        let planted: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        let appended: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        let mutants: [(String, Sources, Sources)] = [
            ("the real record named by the model", planted("Sources/NapCat/MenuStateModel.swift", "let zz = UnpairRecord." + Self.realRecord),
             tests),
            ("the real file named by the controller", planted("Sources/NapCat/PairingController.swift",
                                                              "let zz = UnpairRecordFile." + Self.realRecord + ".delete()"), tests),
            ("a second record built in the app", planted(Self.appWiringPath, "let zz = UnpairRecord(medium: KeychainTopicStore.zz)"), tests),
            ("a record file built on another path", planted("Sources/NapCat/MenuContentView.swift", "let zz = UnpairRecordFile.init(path: p)"),
             tests),
            ("a test naming the real record", sources, tests.map {
                $0.name == "Tests/NapCatTests/UnpairRecordTests.swift" ? ($0.name, $0.text + "\nlet zz = UnpairRecord." + Self.realRecord) : $0 }),
            // #268: the real preferences copy.
            ("a second preferences copy built in the app", appended(Self.appWiringPath,
                                                                   "let zz = UnpairRecordPreference(defaults: .standard, domain: d, flush: { true })"),
             tests),
            ("a preferences copy built init-spelled in the model", appended("Sources/NapCat/MenuStateModel.swift",
                                                                           "let zz = UnpairRecordPreference.init(defaults: d, domain: nil, flush: f)"),
             tests),
            ("the real preferences copy named by the model", appended("Sources/NapCat/MenuStateModel.swift",
                                                                     "let zz = UnpairRecordPreference." + Self.realPreference), tests),
            ("the real preferences copy written from the controller", appended("Sources/NapCat/PairingController.swift",
                                                                              "let zz = UnpairRecordPreference." + Self.realPreference + ".delete()"),
             tests),
            ("a second record over the real preferences copy", appended(Self.recordPath, "let zz = UnpairRecord(medium: UnpairRecordFile("
                + "path: nil), preference: UnpairRecordPreference." + Self.realPreference + ")"), tests),
            ("a test naming the real preferences copy", sources, tests.map {
                $0.name == "Tests/NapCatTests/UnpairRecordTests.swift"
                    ? ($0.name, $0.text + "\nlet zz = UnpairRecordPreference." + Self.realPreference) : $0 }),
            // #339: the real live marker and its file.
            ("the real marker named by the model", appended("Sources/NapCat/MenuStateModel.swift",
                                                           "let zz = PairingLiveMarker." + Self.realMarker), tests),
            ("the marker's real file named by the controller", appended("Sources/NapCat/PairingController.swift",
                                                                       "let zz = UnpairRecordFile." + Self.realLiveFile + ".delete()"), tests),
            ("a second marker built in the app", appended(Self.appWiringPath, "let zz = PairingLiveMarker(medium: FakeItems())"), tests),
            ("a second marker built init-spelled in the slot's file", appended("Sources/NapCat/PairedKeyStore.swift",
                                                                              "let zz = PairingLiveMarker.init(medium: m)"), tests),
            ("a second marker over the marker's real file", appended(Self.markerPath,
                                                                     "let zz = PairingLiveMarker(medium: UnpairRecordFile." + Self.realLiveFile + ")"),
             tests),
            ("a test naming the real marker", sources, tests.map {
                $0.name == "Tests/NapCatTests/PairingLiveMarkerTests.swift" ? ($0.name, $0.text + "\nlet zz = PairingLiveMarker." + Self.realMarker) : $0 }),
            ("a test naming the marker's real file", sources, tests.map {
                $0.name == "Tests/NapCatTests/PairingLiveMarkerTests.swift"
                    ? ($0.name, $0.text + "\nlet zz = UnpairRecordFile." + Self.realLiveFile) : $0 }),
        ]
        for (name, mutantSources, mutantTests) in mutants {
            #expect(mutantSources.map { $0.text } != sources.map { $0.text } || mutantTests.map { $0.text } != tests.map { $0.text },
                    "canary '\(name)' did not apply")
            #expect(!Self.realRecordFailures(sources: mutantSources, tests: mutantTests).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: names that only contain the pinned ones.
        #expect(Self.realRecordFailures(sources: planted("Sources/NapCat/MenuStateModel.swift",
                                                         "let zzApprovalsFolderCount = 1, UnpairRecordFiles = 2, isUnpairRecord = 3,"
                                                             + " zzOwnPreferencesCount = 4, UnpairRecordPreferences = 5,"
                                                             + " zzMarkerFileCount = 6, PairingLiveMarkers = 7, isPairingLive = 8"),
                                        tests: tests).isEmpty)
        #expect(tests.contains { $0.name == "Tests/NapCatTests/PairingLiveMarkerTests.swift" }, "vacuity: the marker's own tests are read")
    }

    // MARK: - 10. The slot's item is read under the deadline (#316)

    /// A read of the paired key waits at most the deadline's one constant
    /// for the keychain, one read at a time, a late answer dropped. The
    /// deadline's type is named at its declaration, its initializer's
    /// default and the app's wiring line alone, where it is built once, over
    /// the real item, with no deadline of its own (lock 1 pins that line
    /// whole). Its code is pinned whole — its read, the reader's turn, its
    /// constants, its queue, its members — and its file names no global or
    /// main queue, no task, no wall clock, no sleep and no wait without a
    /// deadline. Files are read by their paths from the repository root.
    static let deadlinePath = "Sources/NapCat/" + deadlineFile
    static let deadlineInitLine = "init(_ store: any TopicStore, seconds: Double = KeychainReadDeadline.seconds) {"
    static let deadlineNameSites: [String: [String: Int]] = [
        deadlinePath: [deadlineDeclaration: 1, deadlineInitLine: 1],
        appWiringPath: [wiringLine: 1],
    ]
    /// The deadline's code, whole (comment-stripped, flattened).
    static let deadlineCode: String = MenuPanelStructureTests.flat("""
        import Foundation
        import os
        final class KeychainReadDeadline: TopicStore, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable, @unchecked Sendable {
            static let seconds: Double = 2
            static let unansweredStatus: Int32 = ETIMEDOUT
            private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "keychain")
            private let store: any TopicStore
            private let seconds: Double
            private let reader = DispatchQueue(label: "com.muratalkan.napcat.keychain.read", qos: .userInitiated)
            private let lock = NSLock()
            private var readOut = false
            private var overdue = false
            init(_ store: any TopicStore, seconds: Double = KeychainReadDeadline.seconds) {
                self.store = store
                self.seconds = seconds
            }
            func read() -> TopicStoreRead {
                let deadline = DispatchTime.now() + seconds
                guard !locked({ overdue }) else { return .failed(status: Self.unansweredStatus) }
                let call = ReadCall()
                reader.async { self.serve(call) }
                _ = call.answered.wait(timeout: deadline)
                let (answer, becameOverdue) = locked { () -> (TopicStoreRead?, Bool) in
                    if let answer = call.answer { return (answer, false) }
                    call.givenUp = true
                    guard readOut, !overdue else { return (nil, false) }
                    overdue = true
                    return (nil, true)
                }
                if becameOverdue { Self.logger.error("keychain: a read had no answer in time — it counts as unreadable until it returns") }
                return answer ?? .failed(status: Self.unansweredStatus)
            }
            func write(_ text: String) -> Bool {
                store.write(text)
            }
            func delete() -> Bool {
                store.delete()
            }
            private func serve(_ call: ReadCall) {
                let starts = locked { () -> Bool in
                    guard !call.givenUp else { return false }
                    readOut = true
                    return true
                }
                guard starts else { return }
                let answer = store.read()
                let dropped = locked { () -> Bool in
                    readOut = false
                    overdue = false
                    guard !call.givenUp else { return true }
                    call.answer = answer
                    return false
                }
                if dropped {
                    Self.logger.notice("keychain: a late answer to a read was dropped")
                } else {
                    call.answered.signal()
                }
            }
            private func locked<T>(_ body: () -> T) -> T {
                lock.lock()
                defer { lock.unlock() }
                return body()
            }
            private final class ReadCall: @unchecked Sendable {
                let answered = DispatchSemaphore(value: 0)
                var givenUp = false
                var answer: TopicStoreRead?
            }
            var description: String { "keychain read deadline (redacted)" }
            var debugDescription: String { description }
            var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
        }
        """)
    /// What the deadline's file never names: a global or main queue, a
    /// task, the wall clock, a sleep, or a wait with no deadline.
    static let deadlineBans: [String] = [#"\bDispatchQueue\s*\.\s*global\b"#, #"\.\s*global\s*\("#, #"\bDispatchQueue\s*\.\s*main\b"#,
                                         #"\bTask\b"#, #"\bdistantFuture\b"#, #"\bDispatchWallTime\b"#, #"\bDate\s*\("#, #"sleep"#,
                                         #"\.\s*wait\s*\(\s*\)"#]

    /// `sources`: the four targets, comment-stripped, by path.
    static func deadlineFailures(_ sources: Sources) -> [String] {
        let deadline = text(deadlinePath, in: sources)
        guard !deadline.isEmpty, !text(appWiringPath, in: sources).isEmpty else {
            return ["the deadline's file or the wiring is missing — the deadline lock would be vacuous"]
        }
        var failures = appSiteFailures(#"\bKeychainReadDeadline\b"#, in: sources, allowed: deadlineNameSites,
                                       rule: "the deadline is declared once and built by the app's wiring alone, over the real item, "
                                           + "with its one constant")
        if MenuPanelStructureTests.flat(deadline) != deadlineCode {
            failures.append("the deadline's code — its read, the reader's turn, its constants, its queue, its members — exactly as pinned")
        }
        for token in deadlineBans {
            failures += appSiteFailures(token, in: sources.filter { $0.name == deadlinePath }, allowed: [:],
                                        rule: "the deadline names no global or main queue, task, wall clock, sleep or endless wait")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theSlotsItemIsReadUnderTheDeadline() throws {
        let sources = try Self.filesByPath(ApprovalChannelStructureTests.directories, strip: LidGuardStructureTests.codeOnly)
        #expect(Self.deadlineFailures(sources).isEmpty, "\(Self.deadlineFailures(sources))")
        let byName = try ApprovalChannelStructureTests.sources()
        #expect(Self.compareFailures(byName).isEmpty, "\(Self.compareFailures(byName))")
        let model = "Sources/NapCat/MenuStateModel.swift"
        let appended: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        let edited: (String, String, String) -> Sources = { path, old, new in
            sources.map { $0.name == path ? ($0.name, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
        }
        // The wiring (lock 1's line too): the bare item handed to the slot,
        // a deadline of the wiring's own, and the deadline over another store.
        let realItemArgument = "KeychainReadDeadline(KeychainTopicStore." + Self.realItem + ")"
        let wiring: [(String, String)] = [
            ("the bare item handed to the slot", "KeychainTopicStore." + Self.realItem),
            ("a seconds: argument at the wiring", "KeychainReadDeadline(KeychainTopicStore." + Self.realItem + ", seconds: 600)"),
            ("the deadline built over another store", "KeychainReadDeadline(KeychainTopicStore." + Self.topicItem + ")"),
        ]
        #expect(ApprovalChannelStructureTests.count(realItemArgument, in: Self.text(Self.appWiringPath, in: sources)) == 1,
                "vacuity: the wiring builds the deadline over the real item")
        for (name, replacement) in wiring {
            let mutant: Sources = edited(Self.appWiringPath, realItemArgument, replacement)
            let mutantByName: Sources = Self.mutate(byName, "NapCatApp.swift") { $0.replacingOccurrences(of: realItemArgument, with: replacement) }
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.deadlineFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
            #expect(!Self.compareFailures(mutantByName).isEmpty, "lock 1 must fail on '\(name)'")
        }
        // The deadline's code: each part of it bent, in place.
        let deadline = Self.deadlinePath
        let code: [(String, String, String)] = [
            ("the wait made endless", "_ = call.answered.wait(timeout: deadline)", "call.answered.wait()"),
            ("the overdue check dropped", "guard !locked({ overdue }) else { return .failed(status: Self.unansweredStatus) }\n", ""),
            ("an answer kept in a member", "    private var overdue = false\n",
             "    private var overdue = false\n    private var kept: TopicStoreRead?\n"),
            ("the wrapped read made on the caller", "reader.async { self.serve(call) }", "self.serve(call)"),
            ("the queue made concurrent", "qos: .userInitiated)", "qos: .userInitiated, attributes: .concurrent)"),
            ("the constant made a var", "static let seconds: Double = 2", "static var seconds: Double = 2"),
            ("a given-up call read at its turn", "            guard !call.givenUp else { return false }\n", ""),
            ("a late answer handed on", "            guard !call.givenUp else { return true }\n", ""),
            ("overdue never ended", "            overdue = false\n", ""),
            ("the lock held across the wrapped read", "        guard starts else { return }\n        let answer = store.read()\n",
             "        guard starts else { return }\n        let answer = locked { store.read() }\n"),
        ]
        for (name, old, new) in code {
            #expect(ApprovalChannelStructureTests.count(old, in: Self.text(deadline, in: sources)) == 1, "vacuity: '\(name)' applies once")
            let mutant: Sources = edited(deadline, old, new)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.deadlineFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // The type named elsewhere: built a second time, aliased, extended.
        let elsewhere: [(String, Sources)] = [
            ("a second deadline in the model", appended(model, "let zz = KeychainReadDeadline(FakeItems())")),
            ("a second deadline, init-spelled", appended(model, "let zz = KeychainReadDeadline.init(FakeItems(), seconds: 9)")),
            ("the type aliased", appended(model, "typealias ZZ = KeychainReadDeadline")),
            ("the type extended", appended(model, "extension KeychainReadDeadline { var zz: Int { 0 } }")),
            ("a backticked second deadline", appended(model, "let zz = `KeychainReadDeadline`(FakeItems())")),
        ]
        for (name, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.deadlineFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // Each ban bites through the lock's own engine, alone.
        let probes: [String] = ["DispatchQueue.global(qos: .utility)", "let q: DispatchQueue = .global()", "DispatchQueue.main.async {}",
                                "Task { }", "s.wait(timeout: .distantFuture)", "DispatchWallTime.now()", "Date()", "usleep(5)", "s.wait()"]
        #expect(probes.count == Self.deadlineBans.count)
        for (ban, probe) in zip(Self.deadlineBans, probes) {
            #expect(ApprovalRecordPathStructureTests.hits(ban, in: probe), "'\(ban)' does not match '\(probe)'")
        }
        // Over-match controls: words that only contain the pinned name, and
        // a whole-line comment naming the shapes, elsewhere and in the file.
        let near: Sources = appended(model, "let zzKeychainReadDeadlines = 1, isKeychainReadDeadline = 2, deadlineSeconds = 3"
                                        + LidGuardStructureTests.codeOnly("\n/// never KeychainReadDeadline(store, seconds: 9) here"))
        #expect(near.map { $0.text } != sources.map { $0.text } && Self.deadlineFailures(near).isEmpty,
                "over-match: \(Self.deadlineFailures(near))")
        let commented: Sources = appended(deadline, LidGuardStructureTests.codeOnly("/// never DispatchQueue.global(), never Task { }, never wait()"))
        #expect(Self.deadlineFailures(commented).isEmpty, "over-match: \(Self.deadlineFailures(commented))")
    }

    // MARK: - 11. The record's code and its second copy's sites (#268)

    /// The record's file, its slot, the controller, the key list and the
    /// app, by path.
    static let slotPath = "Sources/NapCat/PairedKeyStore.swift"
    static let controllerPath = "Sources/NapCat/PairingController.swift"
    static let keysPath = "Sources/NapCat/DefaultsKeys.swift"

    /// Each pinned whole, in the record's file once (comment-stripped,
    /// flattened): the record's reading, a reading's hold, its Unpair write,
    /// its clear, its try again, its standing, a stored copy's reading, the
    /// one-at-a-time rule; the copy's binding, read, write and removal; and
    /// the file's write, its fresh file (`mkostemp`) included. AMENDED
    /// (#343): the standing follows the file's write alone.
    static let recordCode: [(what: String, code: String)] = [
        ("the record's reading", MenuPanelStructureTests.flat("""
            func reading() -> Reading {
                Reading(records: [locked { kept }, Self.stored(in: medium), Self.stored(in: preference)])
            }
            """)),
        ("a reading's hold", MenuPanelStructureTests.flat("""
            func holds(_ held: TopicStoreRead) -> Bool {
                if case .notFound = held { return false }
                let item = UnpairRecord.digest(of: held)
                return records.contains { named in
                    guard let named else { return false }
                    guard let recorded = named.item, let item else { return true }
                    return recorded == item
                }
            }
            """)),
        ("Unpair's record", MenuPanelStructureTests.flat("""
            func record(_ held: TopicStoreRead) {
                mutate {
                    let named = Named(item: Self.digest(of: held))
                    let text = Self.text(of: named)
                    locked {
                        kept = named
                        fileOwed = true
                        copyOwed = true
                    }
                    let fileWritten = medium.write(text)
                    let copyWritten = preference.write(text)
                    locked {
                        fileOwed = !fileWritten
                        copyOwed = !copyWritten
                    }
                }
            }
            """)),
        ("the clear", MenuPanelStructureTests.flat("""
            func clear() {
                mutate {
                    locked {
                        fileOwed = false
                        copyOwed = false
                    }
                    let fileGone = medium.delete()
                    let copyGone = preference.delete()
                    guard fileGone, copyGone else { return }
                    locked { kept = nil }
                }
            }
            """)),
        ("the try again", MenuPanelStructureTests.flat("""
            func writeOwed() {
                mutate {
                    let (named, file, copy) = locked { (kept, fileOwed, copyOwed) }
                    guard let named, file || copy else { return }
                    let text = Self.text(of: named)
                    if file, medium.write(text) { locked { fileOwed = false } }
                    if copy, preference.write(text) { locked { copyOwed = false } }
                }
            }
            """)),
        ("the standing", MenuPanelStructureTests.flat("""
            var standing: Standing {
                locked {
                    guard kept != nil else { return .none }
                    return fileOwed ? .unrecorded : .kept
                }
            }
            """)),
        ("a stored copy's reading", MenuPanelStructureTests.flat("""
            private static func stored(in store: any TopicStore) -> Named? {
                switch store.read() {
                case .notFound: return nil
                case .found(let text): return named(from: text) ?? Named(item: nil)
                case .failed: return Named(item: nil)
                }
            }
            """)),
        ("one mutation at a time", MenuPanelStructureTests.flat("""
            private func mutate(_ body: () -> Void) {
                mutation.lock()
                defer { mutation.unlock() }
                body()
            }
            """)),
        ("the copy's binding", MenuPanelStructureTests.flat(realPreferenceLine + """
                UserDefaults.standard.synchronize()
            })
            """)),
        ("the copy's read", MenuPanelStructureTests.flat("""
            func read() -> TopicStoreRead {
                guard let domain else { return .failed(status: -1) }
            """ + "\n" + copyReadLine + """
                    return .notFound
                }
                guard let text = stored as? String, text.utf8.count <= UnpairRecordFile.maxBytes else { return .failed(status: -1) }
                return .found(text)
            }
            """)),
        ("the copy's write", MenuPanelStructureTests.flat("""
            func write(_ text: String) -> Bool {
                guard domain != nil else { return false }
                defaults.set(text, forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)
                return flush() && read() == .found(text)
            }
            """)),
        ("the copy's removal", MenuPanelStructureTests.flat("""
            func delete() -> Bool {
                guard domain != nil else { return false }
                defaults.removeObject(forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)
                return flush() && read() == .notFound
            }
            """)),
        ("the file's write", MenuPanelStructureTests.flat("""
            func write(_ text: String) -> Bool {
                guard let path, let slash = path.lastIndex(of: "/"), Self.prepareFolder(String(path[..<slash])) else { return false }
                var template = Array((path + ".XXXXXX").utf8CString)
                let descriptor = mkostemp(&template, O_CLOEXEC)
                guard descriptor >= 0 else { return false }
                let temporary = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                let bytes = Array(text.utf8)
                var written = 0
                while written < bytes.count {
                    let wrote = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress! + written, $0.count - written) }
                    if wrote < 0 && errno == EINTR { continue }
                    guard wrote > 0 else { break }
                    written += wrote
                }
                let synced = written == bytes.count && fsync(descriptor) == 0
                let closed = close(descriptor) == 0
                guard synced, closed, rename(temporary, path) == 0 else {
                    unlink(temporary)
                    return false
                }
                return true
            }
            """)),
    ]

    /// The controller's try again and its refresh, whole: the standing read
    /// before and after, the slot's try again between, no slot read; and the
    /// refresh tries again first. AMENDED (#339): the refresh logs
    /// `pairing.notLive` when the reading it stores is not live (it stores
    /// a reading only when it changed).
    static let controllerCode: [(what: String, code: String)] = [
        ("the controller's try again", MenuPanelStructureTests.flat("""
            func keepUnpairRecord() {
                let before = keys.unpairStanding
                keys.keepUnpairRecord()
                let after = keys.unpairStanding
                if after == .unrecorded {
                    audit(.unpairUnrecorded)
                } else if before == .unrecorded, after == .kept {
                    audit(.unpairRecorded)
                }
                if (before == .unrecorded) != (after == .unrecorded) { onPaneChange?() }
            }
            """)),
        // AMENDED (#355, deliberate): with no pairing stored, the refresh
        // reads the slot's display-only check for a marker of the earlier
        // form (no keychain read), and stores it beside the reading.
        ("the refresh", MenuPanelStructureTests.flat("""
            func refreshPaired() {
                keepUnpairRecord()
                let read = keys.read()
                let earlier = read == .notPaired && keys.holdsEarlierPairing
                guard read != paired || earlier != earlierPairing else { return }
                paired = read
                earlierPairing = earlier
                if read == .notLive { audit(.notLive) }
                onPaneChange?()
            }
            """)),
    ]

    /// #343: the slot's standing, whole (flattened): the record's standing,
    /// read once, and not saved only while the marker's removal is owed
    /// too; none and kept as the record has them.
    static let slotStandingBody = "var unpairStanding: UnpairRecord.Standing { let standing = unpairs.standing"
        + " return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing }"

    /// The quit: the kill switch, then the try again, adjacent, in the
    /// shutdown revert. AMENDED (the Replies switch, deliberate): Replies end
    /// first.
    static let quitPair: String = "replies?.shutdown() remoteApprovals?.shutdown() pairing?.keepUnpairRecord()"

    /// Every `medium` and `preference` in the record's own file (both are
    /// private to the record, so the compiler keeps every other file off
    /// them): the two stored copies kept, handed in, read by the reading,
    /// written by Unpair's record and the try again, removed by the clear.
    static let recordStoreSites: [String: Int] = [
        realRecordLine: 2, "private let medium: any TopicStore": 1, "private let preference: any TopicStore": 1,
        "init(medium: any TopicStore, preference: any TopicStore) {": 2, "self.medium = medium": 2,
        "self.preference = preference": 2,
        "Reading(records: [locked { kept }, Self.stored(in: medium), Self.stored(in: preference)])": 2,
        "let fileWritten = medium.write(text)": 1, "let copyWritten = preference.write(text)": 1,
        "let fileGone = medium.delete()": 1, "let copyGone = preference.delete()": 1,
        "if file, medium.write(text) { locked { fileOwed = false } }": 1,
        "if copy, preference.write(text) { locked { copyOwed = false } }": 1]

    static let copySites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        // AMENDED (#339): the slot's try again spans its lines (its body is
        // pinned whole, lock 12: the marker's owed removal, then the record's
        // owed writes).
        (#"\bkeepUnpairRecord\b"#, [
            slotPath: ["func keepUnpairRecord() {": 1],
            controllerPath: ["func keepUnpairRecord() {": 1, "keys.keepUnpairRecord()": 1, "keepUnpairRecord()": 1],
            appWiringPath: ["pairing?.keepUnpairRecord()": 1]],
         "the try again is declared by the slot and the controller, and called by the refresh and the quit alone"),
        (#"\bwriteOwed\b"#, [recordPath: ["func writeOwed() {": 1], slotPath: ["unpairs.writeOwed()": 1]],
         "the record's try again is called by the slot's alone"),
        // AMENDED (#343): the slot's standing spans its lines (its body is
        // pinned whole, `slotStandingBody`).
        (#"\bunpairStanding\b"#, [
            slotPath: ["var unpairStanding: UnpairRecord.Standing {": 1],
            controllerPath: [paneStateLine: 1, "let before = keys.unpairStanding": 1, "let after = keys.unpairStanding": 1]],
         "the standing is read by the pane's case and the controller's try again alone"),
        (#"\bremoteApprovalsUnpairOutstanding\b"#, [
            keysPath: ["static let remoteApprovalsUnpairOutstanding = \"remoteApprovalsUnpairOutstanding\"": 2],
            recordPath: [copyReadLine: 1, "defaults.set(text, forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)": 1,
                         "defaults.removeObject(forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)": 1]],
         "the copy's key is declared once and named by the copy's read, write and removal alone"),
    ]

    /// `sources`: the four targets, comment-stripped, by path.
    static func copyFailures(_ sources: Sources) -> [String] {
        let record = text(recordPath, in: sources)
        let app = text(appWiringPath, in: sources)
        let slot = text(slotPath, in: sources)
        guard record.contains("final class UnpairRecord"), record.contains("struct UnpairRecordPreference"),
              text(controllerPath, in: sources).contains("final class PairingController"), !app.isEmpty,
              slot.contains("struct PairedKeyStore") else {
            return ["the record's file, the slot, the controller or the app is missing — the copy lock would be vacuous"]
        }
        var failures: [String] = []
        for (what, code) in recordCode where ApprovalChannelStructureTests.count(code, in: MenuPanelStructureTests.flat(record)) != 1 {
            failures.append("\(what) — exactly as pinned, once")
        }
        if ApprovalChannelStructureTests.count(slotStandingBody, in: MenuPanelStructureTests.flat(slot)) != 1 {
            failures.append("the slot's standing: not saved only while the marker's removal and the record's file are both owed"
                + " — exactly as pinned, once")
        }
        let controller = MenuPanelStructureTests.flat(text(controllerPath, in: sources))
        for (what, code) in controllerCode where ApprovalChannelStructureTests.count(code, in: controller) != 1 {
            failures.append("\(what) — exactly as pinned, once")
        }
        let revert = LidGuardStructureTests.memberRange("private func revertStayAwakeIfNeeded(", in: app)
        if revert.map({ ApprovalChannelStructureTests.count(quitPair, in: MenuPanelStructureTests.flat(app[$0])) }) != 1 {
            failures.append("the quit tries the owed writes again right after the kill switch, in the shutdown revert")
        }
        failures += appSiteFailures(#"\b(?:medium|preference)\b"#, in: sources.filter { $0.name == recordPath },
                                    allowed: [recordPath: recordStoreSites],
                                    rule: "the record's two stored copies are read by its reading, written by its Unpair write and its try "
                                        + "again, and removed by its clear, nothing else")
        for (pattern, allowed, rule) in copySites {
            failures += appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theRecordsSecondCopyIsReadWrittenAndTriedAgainAtItsSites() throws {
        let sources = try Self.filesByPath(ApprovalChannelStructureTests.directories, strip: LidGuardStructureTests.codeOnly)
        #expect(Self.copyFailures(sources).isEmpty, "\(Self.copyFailures(sources))")
        let record = Self.recordPath
        let edited: (String, String, String) -> Sources = { path, old, new in
            sources.map { $0.name == path ? ($0.name, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
        }
        let appended: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        let bent: [(String, String, String, String)] = [
            ("the reading leaves the copy out", record, ", Self.stored(in: preference)])", "])"),
            ("a hold needs every copy", record, "return records.contains { named in", "return records.allSatisfy { named in"),
            ("Unpair's record writes no copy", record, "            let copyWritten = preference.write(text)\n",
             "            let copyWritten = false\n"),
            ("the copy written only after the file", record, "let copyWritten = preference.write(text)",
             "let copyWritten = fileWritten && preference.write(text)"),
            ("the clear stops at a refused file removal", record, "            let fileGone = medium.delete()\n",
             "            guard medium.delete() else { return }\n            let fileGone = true\n"),
            ("the clear drops this run's copy after one removal", record, "guard fileGone, copyGone else { return }",
             "guard fileGone || copyGone else { return }"),
            ("the clear leaves the owing", record, "            locked {\n                fileOwed = false\n                copyOwed = false\n            }\n",
             ""),
            ("the try again writes both", record, "if file, medium.write(text)", "if medium.write(text)"),
            // AMENDED (#343): the standing follows the file's write alone.
            ("the standing kept while the file is owed", record, "return fileOwed ? .unrecorded : .kept", "return .kept"),
            ("the standing owed only by both copies", record, "return fileOwed ? .unrecorded : .kept",
             "return fileOwed && copyOwed ? .unrecorded : .kept"),
            ("the slot's standing without the marker", Self.slotPath,
             "        return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing\n", "        return standing\n"),
            ("the slot's standing not saved on the marker alone", Self.slotPath,
             "return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing",
             "return standing == .none ? .none : liveMarker.removalOwed ? .unrecorded : .kept"),
            ("the slot's standing never none", Self.slotPath,
             "return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing",
             "return standing == .unrecorded && liveMarker.removalOwed ? .unrecorded : .kept"),
            ("the copy read through the search list", record,
             "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsUnpairOutstanding]",
             "defaults.object(forKey: DefaultsKey.remoteApprovalsUnpairOutstanding)"),
            ("a value of another shape read as no copy", record,
             "String, text.utf8.count <= UnpairRecordFile.maxBytes else { return .failed(status: -1) }",
             "String, text.utf8.count <= UnpairRecordFile.maxBytes else { return .notFound }"),
            ("the copy's write counted unsaved", record, "return flush() && read() == .found(text)", "return true"),
            ("the copy's binding saves nothing", record, "        UserDefaults.standard.synchronize()\n", "        true\n"),
            ("the file written with no fresh file", record, "let descriptor = mkostemp(&template, O_CLOEXEC)",
             "let descriptor = open(path, O_WRONLY | O_CREAT, 0o600)"),
            ("the refresh with no try again", Self.controllerPath, "        keepUnpairRecord()\n        let read = keys.read()\n",
             "        let read = keys.read()\n"),
            ("the controller's try again reads the slot", Self.controllerPath, "        keys.keepUnpairRecord()\n",
             "        keys.keepUnpairRecord()\n        _ = keys.read()\n"),
            // #339: the not-live line logged at every read, not as it changes.
            ("the refresh logs every not-live read", Self.controllerPath,
             "        guard read != paired || earlier != earlierPairing else { return }\n        paired = read\n        earlierPairing = earlier\n"
                + "        if read == .notLive { audit(.notLive) }\n",
             "        if read == .notLive { audit(.notLive) }\n        guard read != paired || earlier != earlierPairing else { return }\n"
                + "        paired = read\n        earlierPairing = earlier\n"),
            // #355: the earlier form read for a pairing that reads otherwise.
            ("the earlier form read whatever the slot reads", Self.controllerPath,
             "let earlier = read == .notPaired && keys.holdsEarlierPairing", "let earlier = keys.holdsEarlierPairing"),
            ("the quit's try again removed", Self.appWiringPath, "        pairing?.keepUnpairRecord()\n", ""),
            ("the quit's try again before the kill switch", Self.appWiringPath,
             "        remoteApprovals?.shutdown()\n        pairing?.keepUnpairRecord()\n",
             "        pairing?.keepUnpairRecord()\n        remoteApprovals?.shutdown()\n"),
        ]
        for (name, path, old, new) in bent {
            #expect(ApprovalChannelStructureTests.count(old, in: Self.text(path, in: sources)) == 1, "vacuity: '\(name)' applies once")
            let mutant: Sources = edited(path, old, new)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.copyFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        let elsewhere: [(String, Sources)] = [
            ("a second writer of the copy", appended(record, "extension UnpairRecord { func zz() { _ = preference.write(\"x\") } }")),
            ("a second removal of the file", appended(record, "extension UnpairRecord { func zz() { _ = medium.delete() } }")),
            ("the try again called from the model", appended("Sources/NapCat/MenuStateModel.swift",
                                                             "func zz(_ p: PairingController?) { p?.keepUnpairRecord() }")),
            ("the record's try again called from the controller", appended(Self.controllerPath,
                                                                           "func zz(_ r: UnpairRecord) { r.writeOwed() }")),
            ("the standing read by the model", appended("Sources/NapCat/MenuStateModel.swift",
                                                        "func zz(_ k: PairedKeyStore) -> Bool { k.unpairStanding == .kept }")),
            ("the copy's key written elsewhere", appended("Sources/NapCat/MenuStateModel.swift",
                                                          "func zz(_ d: UserDefaults) { d.set(\"x\", forKey: DefaultsKey.remoteApprovalsUnpairOutstanding) }")),
        ]
        for (name, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.copyFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // Over-match controls: words that only contain the pinned names, and
        // a whole-line comment naming the shapes.
        let near: Sources = appended("Sources/NapCat/MenuStateModel.swift",
                                     "let zzMediums = 1, preferences = 2, keepUnpairRecords = 3, writeOwedCount = 4, unpairStandings = 5"
                                         + LidGuardStructureTests.codeOnly("\n/// never pairing?.keepUnpairRecord() here, never preference.write(x)"))
        #expect(near.map { $0.text } != sources.map { $0.text } && Self.copyFailures(near).isEmpty, "over-match: \(Self.copyFailures(near))")
        let nearRecord: Sources = appended(record, "let zzMediums = 1, preferences = 2, mediumCount = 3, preferenceCount = 4"
                                               + LidGuardStructureTests.codeOnly("\n/// never medium.write(x), never preference.delete()"))
        #expect(nearRecord.map { $0.text } != sources.map { $0.text } && Self.copyFailures(nearRecord).isEmpty,
                "over-match: \(Self.copyFailures(nearRecord))")
    }

    // MARK: - 12. The pairing's live marker (#339)

    /// The marker's code, whole (comment-stripped, flattened): its reading
    /// (nothing while removed this run, a removal asked for during the read
    /// winning; otherwise the stored text read strictly), "names" (both
    /// sides there and equal), its write (counted only on the Mac's yes and
    /// the text reading back, then ending "removed" and "owed"), its removal
    /// (removed and owed from before the store is asked), its try again
    /// (nothing called when nothing is owed), the counted removal (the
    /// store's yes and a read finding no marker), its two locks (memory
    /// alone under one, every mutation under the other), its text and its
    /// strict parse. The real binding is spliced in split.
    static let markerCode: String = MenuPanelStructureTests.flat("""
        import Foundation
        import NapCatWire
        final class PairingLiveMarker: @unchecked Sendable {
        """ + "\n" + realMarkerLine + "\n" + #"""
            static let header = "napcat-pairing-live-v2"
            static let earlierHeader = "napcat-pairing-live-v1"
            private let medium: any TopicStore
            private let lock = NSLock()
            private let mutation = NSLock()
            private var removed = false
            private var owed = false
            init(medium: any TopicStore) {
                self.medium = medium
            }
            func reading() -> [UInt8]? {
                guard !locked({ removed }) else { return nil }
                guard case .found(let text) = medium.read(), !locked({ removed }) else { return nil }
                return Self.item(from: text)
            }
            static func names(_ marker: [UInt8]?, _ held: TopicStoreRead) -> Bool {
                guard let marker, let item = UnpairRecord.digest(of: held) else { return false }
                return marker == item
            }
            func mark(naming held: TopicStoreRead) -> Bool {
                guard let item = UnpairRecord.digest(of: held) else { return false }
                let text = Self.text(naming: item)
                return mutate {
                    guard medium.write(text), medium.read() == .found(text) else { return false }
                    locked {
                        removed = false
                        owed = false
                    }
                    return true
                }
            }
            func remove() {
                mutate {
                    locked {
                        removed = true
                        owed = true
                    }
                    removeStored()
                }
            }
            func removeOwed() {
                mutate {
                    guard locked({ owed }) else { return }
                    removeStored()
                }
            }
            var removalOwed: Bool { locked { owed } }
            func holdsEarlierForm() -> Bool {
                guard case .found(let text) = medium.read() else { return false }
                return text.hasPrefix(Self.earlierHeader + "\n")
            }
            private func removeStored() {
                guard medium.delete(), medium.read() == .notFound else { return }
                locked { owed = false }
            }
            private func mutate<T>(_ body: () -> T) -> T {
                mutation.lock()
                defer { mutation.unlock() }
                return body()
            }
            private func locked<T>(_ body: () -> T) -> T {
                lock.lock()
                defer { lock.unlock() }
                return body()
            }
            static func text(naming item: [UInt8]) -> String {
                header + "\n" + "item:" + ApprovalSigning.lowercaseHex(item) + "\n"
            }
            static func item(from text: String) -> [UInt8]? {
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                guard lines.count == 3, lines[0] == header, lines[2].isEmpty, lines[1].hasPrefix("item:") else { return nil }
                guard let item = PairedKeyStore.bytes(fromLowercaseHex: String(lines[1].dropFirst("item:".count))),
                      item.count == ApprovalSigning.digestByteCount else { return nil }
                return item
            }
        }
        """#)

    /// Every `medium` in the marker's file: kept, handed in, read by the
    /// reading, written and read back by the write, removed and read back by
    /// the counted removal; and the real binding's argument label.
    static let markerMediumSites: [String: [String: Int]] = [markerPath: [
        realMarkerLine: 1, "private let medium: any TopicStore": 1, "init(medium: any TopicStore) {": 1, "self.medium = medium": 2,
        "guard case .found(let text) = medium.read(), !locked({ removed }) else { return nil }": 1,
        "guard medium.write(text), medium.read() == .found(text) else { return false }": 2,
        "guard medium.delete(), medium.read() == .notFound else { return }": 2,
        // AMENDED (#355): the display-only read of the earlier form.
        "guard case .found(let text) = medium.read() else { return false }": 1]]
    /// The marker's type: its declaration and its real binding, the slot's
    /// member, init and read, and the app's wiring — no alias, extension,
    /// subclass or second holder anywhere.
    static let markerTypeSites: [String: [String: Int]] = [
        markerPath: ["final class PairingLiveMarker: @unchecked Sendable {": 1, realMarkerLine: 1],
        slotPath: ["private let liveMarker: PairingLiveMarker": 1, slotInitLine: 1,
                   "return PairingLiveMarker.names(marker, held) ? .paired(phone) : .notLive": 1,
                   // AMENDED (#355, deliberate): the signer's read's one decision.
                   signerReadLine: 1],
        appWiringPath: [wiringLine: 1]]
    /// The slot's marker: its member, its init, the read's one reading, the
    /// commit's one write, three removals (Unpair, Try Again, a write that
    /// did not count), the try again's one retry; and the wiring's label.
    /// AMENDED (#343): and the slot's standing's one read of whether the
    /// marker's removal is owed (no I/O).
    static let slotStandingLine = "return standing == .unrecorded && !liveMarker.removalOwed ? .kept : standing"
    /// AMENDED (#355): the signer's read takes the marker's reading once, as
    /// `read()` does; and the slot's display-only check of the earlier form.
    static let earlierPairingLine = "var holdsEarlierPairing: Bool { liveMarker.holdsEarlierForm() }"
    static let liveMarkerSites: [String: [String: Int]] = [
        slotPath: ["private let liveMarker: PairingLiveMarker": 1, slotInitLine: 1, "self.liveMarker = liveMarker": 2,
                   "let marker = liveMarker.reading()": 2, "guard liveMarker.mark(naming: stored) else {": 1,
                   "liveMarker.remove()": 3, "liveMarker.removeOwed()": 1, slotStandingLine: 1, earlierPairingLine: 1],
        appWiringPath: [wiringLine: 1]]
    /// The marker's try again and its owing, by name: declared by the
    /// marker, the try again called by the slot's try again alone.
    /// AMENDED (#343): the owing read by the slot's standing alone.
    static let markerRetrySites: [(pattern: String, allowed: [String: [String: Int]])] = [
        (#"\bremoveOwed\b"#, [markerPath: ["func removeOwed() {": 1], slotPath: ["liveMarker.removeOwed()": 1]]),
        (#"\bremovalOwed\b"#, [markerPath: ["var removalOwed: Bool { locked { owed } }": 1], slotPath: [slotStandingLine: 1]]),
        // AMENDED (#355): the earlier form is read by the slot's one
        // display-only check, which the controller's refresh alone reads.
        (#"\bholdsEarlierForm\b"#, [markerPath: ["func holdsEarlierForm() -> Bool {": 1], slotPath: [earlierPairingLine: 1]]),
        (#"\bholdsEarlierPairing\b"#, [slotPath: [earlierPairingLine: 1],
                                         controllerPath: ["let earlier = read == .notPaired && keys.holdsEarlierPairing": 1]]),
        (#"\bearlierHeader\b"#, [markerPath: [#"static let earlierHeader = "napcat-pairing-live-v1""#: 1,
                                                 #"return text.hasPrefix(Self.earlierHeader + "\n")"#: 1]]),
    ]
    /// The slot's try again, whole: the marker's owed removal first, then
    /// the record's owed writes.
    static let slotKeepBody = "func keepUnpairRecord() { liveMarker.removeOwed() unpairs.writeOwed() }"

    /// `sources`: the four targets, comment-stripped, by path.
    static func markerFailures(_ sources: Sources) -> [String] {
        let marker = text(markerPath, in: sources)
        guard !marker.isEmpty, text(slotPath, in: sources).contains("struct PairedKeyStore"), !text(appWiringPath, in: sources).isEmpty else {
            return ["the marker's file, the slot or the wiring is missing — the marker lock would be vacuous"]
        }
        var failures: [String] = []
        if MenuPanelStructureTests.flat(marker) != markerCode {
            failures.append("the marker's code — its reading, names, write, removal, try again, locks, text and parse — exactly as pinned")
        }
        if ApprovalChannelStructureTests.count(slotKeepBody, in: MenuPanelStructureTests.flat(text(slotPath, in: sources))) != 1 {
            failures.append("the slot's try again removes the marker's owed removal first, then the record's owed writes — exactly as pinned")
        }
        failures += appSiteFailures(#"\bmedium\b"#, in: sources.filter { $0.name == markerPath }, allowed: markerMediumSites,
                                    rule: "the marker's medium is read, written and removed at its pinned sites alone")
        failures += appSiteFailures(#"\bPairingLiveMarker\b"#, in: sources, allowed: markerTypeSites,
                                    rule: "the marker's type is named at its declaration, its real binding, the slot and the wiring alone")
        failures += appSiteFailures(#"\bliveMarker\b"#, in: sources, allowed: liveMarkerSites,
                                    rule: "the slot reads, writes and removes its marker at its pinned sites alone")
        failures += appSiteFailures(#"\.\s*liveMarker\b"#, in: sources, allowed: [slotPath: ["self.liveMarker = liveMarker": 1]],
                                    rule: "nothing reaches the slot's marker through a member access or a key path but the slot's init")
        for (pattern, allowed) in markerRetrySites {
            failures += appSiteFailures(pattern, in: sources, allowed: allowed,
                                        rule: "the marker's try again is called by the slot's try again alone")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func thePairingsLiveMarkerIsReadWrittenAndRemovedAtItsSites() throws {
        let sources = try Self.filesByPath(ApprovalChannelStructureTests.directories, strip: LidGuardStructureTests.codeOnly)
        #expect(Self.markerFailures(sources).isEmpty, "\(Self.markerFailures(sources))")
        let marker = Self.markerPath
        let slot = Self.slotPath
        let edited: (String, String, String) -> Sources = { path, old, new in
            sources.map { $0.name == path ? ($0.name, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
        }
        let appended: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        // The marker's code bent in place: the structural twins of the
        // marker's mutants, and its neighbours.
        let bent: [(String, String, String, String)] = [
            ("paired with no marker", slot, "return PairingLiveMarker.names(marker, held) ? .paired(phone) : .notLive", "return .paired(phone)"),
            ("names true with nothing on either side", marker,
             "guard let marker, let item = UnpairRecord.digest(of: held) else { return false }",
             "guard let marker, let item = UnpairRecord.digest(of: held) else { return true }"),
            ("names true for any marker", marker, "return marker == item", "return true"),
            ("the parse takes any digest length", marker, "item.count == ApprovalSigning.digestByteCount else { return nil }",
             "!item.isEmpty else { return nil }"),
            ("the parse takes a wildcard", marker, "guard let item = PairedKeyStore.bytes(", "guard let item = lines[1] == \"item:unknown\" ? [] : PairedKeyStore.bytes("),
            ("the reading ignores the removal", marker, "        guard !locked({ removed }) else { return nil }\n", ""),
            ("the reading ignores a removal asked for during the read", marker, ", !locked({ removed }) else { return nil }", " else { return nil }"),
            ("the write counted with no read-back", marker, "guard medium.write(text), medium.read() == .found(text) else { return false }",
             "guard medium.write(text) else { return false }"),
            ("a counted write leaves the removal", marker, "                removed = false\n", ""),
            ("the removal not counted as removed before it is asked", marker, "                removed = true\n", ""),
            ("a removal counted without the read-back", marker, "guard medium.delete(), medium.read() == .notFound else { return }",
             "guard medium.delete() else { return }"),
            ("the try again calls the store with nothing owed", marker, "            guard locked({ owed }) else { return }\n", ""),
            ("the reading kept across reads", marker, "    private var owed = false\n", "    private var owed = false\n    private var zzKept: [UInt8]?\n"),
            ("the lock held across a store call", marker, "        guard medium.delete(), medium.read() == .notFound else { return }\n",
             "        guard locked({ medium.delete() }), medium.read() == .notFound else { return }\n"),
            ("the slot's try again without the marker", slot, "        liveMarker.removeOwed()\n", ""),
            ("the slot's try again writes the record first", slot, "        liveMarker.removeOwed()\n        unpairs.writeOwed()\n",
             "        unpairs.writeOwed()\n        liveMarker.removeOwed()\n"),
            ("Unpair removes no marker", slot, "        liveMarker.remove()\n        unpairs.record(items.read())\n",
             "        unpairs.record(items.read())\n"),
            ("no removal after a marker write that did not count", slot,
             "        guard liveMarker.mark(naming: stored) else {\n            liveMarker.remove()\n",
             "        guard liveMarker.mark(naming: stored) else {\n"),
        ]
        for (name, path, old, new) in bent {
            #expect(ApprovalChannelStructureTests.count(old, in: Self.text(path, in: sources)) == 1, "vacuity: '\(name)' applies once")
            let mutant: Sources = edited(path, old, new)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.markerFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // The marker reached elsewhere: another holder, a write, a removal
        // or a try again of it outside the slot, its type aliased or
        // extended, the slot's marker behind a dot.
        let elsewhere: [(String, Sources)] = [
            ("a second holder of a marker in the model", appended("Sources/NapCat/MenuStateModel.swift", "let zz: PairingLiveMarker? = nil")),
            ("the marker written from the controller", appended(Self.controllerPath,
                                                                "func zz(_ m: PairingLiveMarker) -> Bool { m.mark(naming: .notFound) }")),
            ("the marker's type taken as a value in the wiring", appended(Self.appWiringPath, "func zz() { _ = PairingLiveMarker.self }")),
            ("the type aliased", appended("Sources/NapCat/MenuStateModel.swift", "typealias ZZ = PairingLiveMarker")),
            ("the type extended", appended(marker, "extension PairingLiveMarker { func zz() { _ = medium.delete() } }")),
            ("a fourth removal in the slot", appended(slot, "extension PairedKeyStore { func zz() { liveMarker.remove() } }")),
            ("the slot's marker behind a dot", appended(slot, "extension PairedKeyStore { func zz() { self.liveMarker.remove() } }")),
            ("a second try again of the marker", appended(slot, "extension PairedKeyStore { func zz() { liveMarker.removeOwed() } }")),
            ("the owing read elsewhere", appended("Sources/NapCat/MenuStateModel.swift", "func zz(_ m: PairingLiveMarker) -> Bool { m.removalOwed }")),
            // #343: the slot's standing reads the owing once, and nothing
            // else in the slot reads it.
            ("the owing read a second time in the slot", appended(slot, "extension PairedKeyStore { var zz: Bool { liveMarker.removalOwed } }")),
            ("a backticked marker in the slot", appended(slot, "extension PairedKeyStore { func zz() { `liveMarker`.remove() } }")),
        ]
        for (name, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.markerFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // Over-match controls: words that only contain the pinned names, and
        // a whole-line comment naming the shapes, elsewhere and in the file.
        let near: Sources = appended("Sources/NapCat/MenuStateModel.swift",
                                     "let zzLiveMarkers = 1, liveMarkerCount = 2, PairingLiveMarkers = 3, removeOwedCount = 4, isRemovalOwed = 5, mediums = 6"
                                         + LidGuardStructureTests.codeOnly("\n/// never liveMarker.remove() here, never PairingLiveMarker(medium: m)"))
        #expect(near.map { $0.text } != sources.map { $0.text } && Self.markerFailures(near).isEmpty, "over-match: \(Self.markerFailures(near))")
        let commented: Sources = appended(marker, LidGuardStructureTests.codeOnly("/// never medium.write(x) here, never removed = false"))
        #expect(Self.markerFailures(commented).isEmpty, "over-match: \(Self.markerFailures(commented))")
    }

    // MARK: - 13. The Mac key block and the enclave (#355)

    static let enclavePath = "Sources/NapCat/MacEnclaveSigner.swift"
    static let signerPath = "Sources/NapCat/MacSigner.swift"
    static let ceremonyPath = "Sources/NapCat/PairingCeremony.swift"

    /// The enclave's file, its access control: signing alone, after the
    /// first unlock, this Mac only — every line naming the enclave or an
    /// access control, in the four targets.
    static let accessibilityLine = "static var accessibility: CFString { kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }"
    static let flagsLine = "static var flags: SecAccessControlCreateFlags { [.privateKeyUsage] }"
    static let accessControlCall = "SecAccessControlCreateWithFlags(nil, accessibility, flags, nil)"
    static let enclaveSites: [String: [String: Int]] = [enclavePath: [
        flagsLine: 1, "static func accessControl() -> SecAccessControl? {": 1, accessControlCall: 1,
        "guard SecureEnclave.isAvailable, let access = Self.accessControl(),": 1,
        "let key = try? SecureEnclave.P256.Signing.PrivateKey(accessControl: access) else { return nil }": 1,
        "guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: Data(block.enclaveBlock)) else { return nil }": 1]]

    /// The live enclave seam: declared, and built by the pairing wiring.
    // AMENDED (#388, deliberate): and by the Replies wiring, on its one
    // signer's line (was: the pairing wiring alone).
    static let liveEnclaveSites: [String: [String: Int]] = [
        enclavePath: ["struct MacEnclaveSigner: MacEnclave {": 1],
        controllerPath: ["enclave: MacEnclaveSigner(),": 1],
        "Sources/NapCat/" + ReplyLinkHostStructureTests.switchFile: [RepliesStructureTests.signerLine: 1]]

    /// Every line naming the block's type in the four targets: the signer's
    /// declarations, the enclave's make and restore, the slot's one write and
    /// its private text and parse, and the controller's one member and the
    /// two functions that make it. No ceremony value names it.
    static let blockTypeSites: [String: [String: Int]] = [
        // AMENDED (#371, deliberate): the signer's read hands out the
        // paired phone beside the block, and the offer's and the status's
        // signing paths, each private to the signer and pinned whole
        // (`ReplyOfferValueStructureTests`), take the block of that read.
        signerPath: ["struct MacKeyBlock: Sendable {": 1, "case paired(MacKeyBlock, PairedPhone)": 1, "func makeKey() -> MacKeyBlock?": 1,
                     "func restore(_ block: MacKeyBlock) -> RestoredMacKey?": 1,
                     "static func signature(of signable: MacSignable, with block: MacKeyBlock, enclave: any MacEnclave) -> MacSigning {": 1,
                     "static func selfTest(_ block: MacKeyBlock, nonce: [UInt8], enclave: any MacEnclave) -> Bool {": 1,
                     "private static func offer(_ terms: ReplyOfferTerms, under pairing: SlotPairing?, with block: MacKeyBlock,": 1,
                     "private static func status(_ terms: ReplyStatusTerms, under pairing: SlotPairing?, with block: MacKeyBlock,": 1,
                     "extension MacKeyBlock: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {": 1],
        enclavePath: ["func makeKey() -> MacKeyBlock? {": 1, "func restore(_ block: MacKeyBlock) -> RestoredMacKey? {": 1,
                      "return MacKeyBlock(enclaveBlock: Array(key.dataRepresentation), macKey: Array(key.publicKey.x963Representation))": 1],
        slotPath: [slotCommitHead: 2, "private static func text(of phone: PairedPhone, block: MacKeyBlock) -> String? {": 1,
                   "private static func pairing(from text: String) -> (phone: PairedPhone, block: MacKeyBlock)? {": 1,
                   "return (phone, MacKeyBlock(enclaveBlock: block, macKey: macKey))": 1],
        controllerPath: [blockMemberLine: 1, "private func makeMacKey(avoiding nonce: [UInt8]) -> MacKeyBlock? {": 1,
                         "private func refuseMacKey(_ line: PairingAudit) -> MacKeyBlock? {": 1]]
    static let blockMemberLine = "private var macKeyBlock: MacKeyBlock?"

    /// The block's bytes: declared, bounded, written into the item and read
    /// out of it by the slot, made and restored by the enclave.
    static let enclaveBlockSites: [String: [String: Int]] = [
        signerPath: ["let enclaveBlock: [UInt8]": 1,
                     "var isWithinBound: Bool { (1...PairedKeyStore.maxMacKeyBlockByteCount).contains(enclaveBlock.count) }": 1],
        slotPath: ["macKeyLabel + ApprovalSigning.lowercaseHex(block.enclaveBlock), codeLabel + phone.fingerprint.lowercaseHex,": 1,
                   "return (phone, MacKeyBlock(enclaveBlock: block, macKey: macKey))": 1],
        enclavePath: ["return MacKeyBlock(enclaveBlock: Array(key.dataRepresentation), macKey: Array(key.publicKey.x963Representation))": 1,
                      "guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: Data(block.enclaveBlock)) else { return nil }": 1]]

    /// The controller's block: held, asked about, set by Begin, dropped
    /// with the nonce after every event, taken and dropped by the commit.
    static let blockMemberSites: [String: [String: Int]] = [controllerPath: [
        blockMemberLine: 1, "var holdsMacKeyBlock: Bool { macKeyBlock != nil }": 1, "macKeyBlock = block": 1,
        "if !state.holdsNonce { macKeyBlock = nil }": 1, "let block = macKeyBlock": 1, "macKeyBlock = nil": 1]]

    /// The commit effect, whole: the block taken and dropped first, then
    /// handed to the slot's one write with the phone of the candidate's two
    /// keys, the self-test over a fresh system nonce that is not the
    /// ceremony's.
    /// AMENDED (the Replies switch, deliberate): every open reply ends
    /// first, for every commit, before the block is taken and the one write.
    static let controllerCommitCase = "case .commit(let candidate): willCommit() let block = macKeyBlock macKeyBlock = nil"
        + " guard let block, let phone = PairedPhone(publicKey: candidate.response.publicKey, macKey: candidate.macKey,"
        + " pairedAt: clock()) else { return .committed(false) }"
        + " return .committed(keys.commit(phone, block: block, selfTest: { kept in"
        + " " + commitSelfTestLine
        + " return MacSigner.selfTest(kept, nonce: testNonce, enclave: enclave) }))"

    /// The signer's read, whole: the slot read as `read()` reads it, the
    /// block on `.paired` alone.
    static let signerReadWhole = "func macKeyRead() -> MacKeyRead { let outstanding = unpairs.reading() let marker = liveMarker.reading()"
        + " let held = items.read() if outstanding.holds(held) { return .unsigned(.unpairOutstanding) } switch held {"
        + " case .found(let text): guard let pairing = Self.pairing(from: text) else { return .unsigned(.unreadable) }"
        + " " + signerReadLine
        + " case .notFound: return .unsigned(.notPaired) case .failed: return .unsigned(.unreadable) } }"

    /// The signer, whole: the slot read at each signature, `.paired` alone
    /// signing, through the one path; and the one path: the typed message,
    /// the restored key's public half equal to the block's Mac key, then
    /// the signature.
    static let signerSignWhole = "func sign(_ signable: MacSignable) -> MacSigning { let outcome: MacSigning = switch keys.macKeyRead() {"
        + " case .paired(let block, _): Self.signature(of: signable, with: block, enclave: enclave)"
        + " case .unsigned(let reading): .refused(Self.refusal(reading)) }"
        + " if case .refused(let refusal) = outcome { audit(refusal) } return outcome }"
    static let signingPathWhole = "static func signature(of signable: MacSignable, with block: MacKeyBlock, enclave: any MacEnclave) -> MacSigning {"
        + " guard let message = signable.message else { return .refused(.messageRefused) }"
        + " guard let key = enclave.restore(block) else { return .refused(.restoreRefused) }"
        + " guard key.publicKey == block.macKey else { return .refused(.keyMismatch) }"
        + " guard let signature = key.sign(message), signature.count == ApprovalSigning.signatureByteCount else {"
        + " return .refused(.signatureRefused) } return .signed(signature) }"

    /// The item's strict read, its opening: the length cap first, then the
    /// split, so a text longer than the longest legal one is refused before
    /// it is cut into lines.
    static let itemLengthCapLine = "guard text.utf8.count <= maxItemByteCount else { return nil }"
    static let itemSplitLine = #"let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)"#
    static let itemReadOpening = "private static func pairing(from text: String) -> (phone: PairedPhone, block: MacKeyBlock)? {"
        + " " + itemLengthCapLine + " " + itemSplitLine

    /// The calls into the seam and the signer's read, by name, in the four
    /// targets.
    static let seamCallSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        // AMENDED (#371, deliberate): and by the signer's offer and status
        // entries, each reading the slot once per signature.
        (#"\bmacKeyRead\b"#, [slotPath: ["func macKeyRead() -> MacKeyRead {": 1],
                               signerPath: ["let outcome: MacSigning = switch keys.macKeyRead() {": 1,
                                            "let outcome: MacSigned<SignedReplyOffer> = switch keys.macKeyRead() {": 1,
                                            "let outcome: MacSigned<SignedReplyStatus> = switch keys.macKeyRead() {": 1]],
         "the slot's block is read by the signer alone"),
        (#"\.\s*restore\s*\(|\bfunc\s+restore\b"#, [signerPath: ["func restore(_ block: MacKeyBlock) -> RestoredMacKey?": 1,
                                                                 "guard let key = enclave.restore(block) else { return .refused(.restoreRefused) }": 1],
                                                    enclavePath: ["func restore(_ block: MacKeyBlock) -> RestoredMacKey? {": 1]],
         "a key is restored on the one signing path alone"),
        (#"\bmakeKey\b"#, [signerPath: ["func makeKey() -> MacKeyBlock?": 1], enclavePath: ["func makeKey() -> MacKeyBlock? {": 1],
                           controllerPath: ["guard let block = enclave.makeKey() else { return refuseMacKey(.macKeyUnavailable) }": 1]],
         "a key is made by Begin alone"),
        (#"\.\s*sign\s*\("#, [signerPath: ["guard let signature = key.sign(message), signature.count == ApprovalSigning.signatureByteCount else {": 1]],
         "a restored key signs on the one signing path alone"),
        (#"\bMacSigner\s*\.\s*selfTest\b"#, [controllerPath: ["MacSigner.selfTest(block, nonce: testNonce, enclave: enclave) else { return refuseMacKey(.macKeySelfTestFailed) }": 1,
                                                              "return MacSigner.selfTest(kept, nonce: testNonce, enclave: enclave)": 1]],
         "the self-test runs at Begin and at the commit alone"),
        (#"\bisNonce\b"#, [ceremonyPath: ["func isNonce(_ bytes: [UInt8]) -> Bool { nonce == bytes }": 1],
                           controllerPath: [commitSelfTestLine: 1]],
         "the ceremony's nonce is compared with the commit's self-test nonce alone"),
        (#""mackey:""#, [slotPath: [#"static let macKeyLabel = "mackey:""#: 1]],
         "the item's block line is spelled by the slot alone"),
    ]

    /// The earlier pairing's builders, payload reader and domains: no app
    /// source names one.
    static let earlierPairingTokens = [#"\bpairingPayload\b"#, #"\bpairingNonce\b"#, #"\bpairingConfirmationMessage\b"#,
                                       #"\bpairingProofMessage\b"#, #"\bpairingRecordNameInput\b"#, #"\bpairDomain\b"#,
                                       #"\bpairConfirmDomain\b"#, #"\bpairProofDomain\b"#, #"\bpairNameLabel\b"#]

    /// `sources`: the four targets, comment-stripped, by path.
    static func macKeyFailures(_ sources: Sources) -> [String] {
        let controller = text(controllerPath, in: sources)
        let slot = text(slotPath, in: sources)
        let signer = text(signerPath, in: sources)
        guard !text(enclavePath, in: sources).isEmpty, !signer.isEmpty, controller.contains("final class PairingController"),
              slot.contains("struct PairedKeyStore"), !text(ceremonyPath, in: sources).isEmpty else {
            return ["the enclave's, the signer's, the slot's, the ceremony's or the controller's file is missing — the Mac key lock would be vacuous"]
        }
        var failures = appSiteFailures(#"\bSecureEnclave\b|\bSecAccessControl\w*"#, in: sources, allowed: enclaveSites,
                                       rule: "one file names the enclave and its access control, at its pinned lines")
        for line in [accessibilityLine, flagsLine, accessControlCall]
        where ApprovalChannelStructureTests.count(line, in: MenuPanelStructureTests.flat(text(enclavePath, in: sources))) != 1 {
            failures.append("the key's access control is signing alone, after the first unlock, this Mac only — exactly as pinned: \(line)")
        }
        failures += appSiteFailures(#"\bMacEnclaveSigner\b"#, in: sources, allowed: liveEnclaveSites,
                                    rule: "the live enclave is declared once and built by two wirings alone, the pairing's and the Replies'")
        failures += appSiteFailures(#"\bMacKeyBlock\b"#, in: sources, allowed: blockTypeSites,
                                    rule: "the block's type is held by the controller once, and by nothing outside the slot and the signer")
        failures += appSiteFailures(#"\benclaveBlock\b"#, in: sources, allowed: enclaveBlockSites,
                                    rule: "the block's bytes are bounded, stored and read back by the slot, made and restored by the enclave")
        failures += appSiteFailures(#"\bmacKeyBlock\b"#, in: sources, allowed: blockMemberSites,
                                    rule: "the controller holds the block at its pinned sites alone")
        if MenuPanelStructureTests.flat(controller).contains("@Published private var macKeyBlock") {
            failures.append("the controller's block is published")
        }
        for (body, file, what) in [
            (controllerCommitCase, controller, "the commit hands the block to the slot's one write and drops its copy — exactly as pinned"),
            (signerReadWhole, slot, "the signer's read reads the slot as read() does — exactly as pinned"),
            (signerSignWhole, signer, "the signer reads the slot at each signature and signs on .paired alone — exactly as pinned"),
            (signingPathWhole, signer, "the one signing path compares the restored public half before it signs — exactly as pinned"),
            (itemReadOpening, slot, "the item's strict read refuses a text longer than the longest legal one before the split — exactly as pinned"),
        ] where ApprovalChannelStructureTests.count(body, in: MenuPanelStructureTests.flat(file)) != 1 {
            failures.append(what)
        }
        for (pattern, allowed, rule) in seamCallSites {
            failures += appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        for token in earlierPairingTokens {
            failures += appSiteFailures(token, in: sources.filter { $0.name.hasPrefix("Sources/NapCat/") }, allowed: [:],
                                        rule: "the app speaks pairing v2 alone: no earlier builder, payload reader or domain")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theMacKeyBlockAndTheEnclaveStayAtTheirSites() throws {
        let sources = try Self.filesByPath(ApprovalChannelStructureTests.directories, strip: LidGuardStructureTests.codeOnly)
        #expect(Self.macKeyFailures(sources).isEmpty, "\(Self.macKeyFailures(sources))")
        let edited: (String, String, String) -> Sources = { path, old, new in
            sources.map { $0.name == path ? ($0.name, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
        }
        let appended: (String, String) -> Sources = { path, line in
            sources.map { $0.name == path ? ($0.name, $0.text + "\n" + line) : $0 }
        }
        let model = "Sources/NapCat/MenuStateModel.swift"
        let bent: [(String, String, String, String)] = [
            ("a presence flag on the key", Self.enclavePath, "[.privateKeyUsage]", "[.privateKeyUsage, .userPresence]"),
            ("a class that is not this Mac's only", Self.enclavePath, "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly",
             "kSecAttrAccessibleAfterFirstUnlock"),
            ("the access control made from other values", Self.enclavePath, Self.accessControlCall,
             "SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAlways, [], nil)"),
            ("the public-half comparison skipped", Self.signerPath,
             "        guard key.publicKey == block.macKey else { return .refused(.keyMismatch) }\n", ""),
            ("the signer signs on any reading", Self.signerPath, "case .unsigned(let reading): .refused(Self.refusal(reading))",
             "case .unsigned: Self.signature(of: signable, with: PairingV2Fixture.macBlock, enclave: enclave)"),
            ("the block handed out on a reading that is not live", Self.slotPath, Self.signerReadLine,
             "return .paired(pairing.block, pairing.phone)"),
            ("the signer's read reads the item twice", Self.slotPath,
             "            guard let pairing = Self.pairing(from: text) else { return .unsigned(.unreadable) }\n",
             "            _ = items.read()\n            guard let pairing = Self.pairing(from: text) else { return .unsigned(.unreadable) }\n"),
            ("the controller keeps its copy through the commit", Self.controllerPath,
             "            let block = macKeyBlock\n            macKeyBlock = nil\n", "            let block = macKeyBlock\n"),
            ("a commit that ends no open reply", Self.controllerPath, "            willCommit()\n", ""),
            ("open replies ended for a paired slot alone", Self.controllerPath, "            willCommit()\n",
             "            if case .paired = keys.read() { willCommit() }\n"),
            ("the block outlives the nonce", Self.controllerPath, "        if !state.holdsNonce { macKeyBlock = nil }\n", ""),
            ("the block published", Self.controllerPath, "    private var macKeyBlock: MacKeyBlock?\n",
             "    @Published private var macKeyBlock: MacKeyBlock?\n"),
            ("the commit's self-test over the ceremony's own nonce", Self.controllerPath, Self.commitSelfTestLine,
             "guard let testNonce = Self.secureNonce() else { return false }"),
            ("the item's length cap dropped", Self.slotPath, "        " + Self.itemLengthCapLine + "\n", ""),
            ("the item's length cap after the split", Self.slotPath,
             "        " + Self.itemLengthCapLine + "\n        " + Self.itemSplitLine + "\n",
             "        " + Self.itemSplitLine + "\n        " + Self.itemLengthCapLine + "\n"),
            ("the item's length cap loosened", Self.slotPath, Self.itemLengthCapLine,
             "guard text.utf8.count <= 2 * maxItemByteCount else { return nil }"),
        ]
        for (name, path, old, new) in bent {
            #expect(ApprovalChannelStructureTests.count(old, in: Self.text(path, in: sources)) >= 1, "vacuity: '\(name)' applies")
            let mutant: Sources = edited(path, old, new)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.macKeyFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        let elsewhere: [(String, Sources)] = [
            ("the enclave named in the model", appended(model, "let zz = SecureEnclave.isAvailable")),
            ("an access control made in the slot", appended(Self.slotPath, "let zz = SecAccessControlCreateWithFlags(nil, a, [], nil)")),
            ("a second live enclave", appended(model, "let zz = MacEnclaveSigner()")),
            ("a second live enclave in the Replies wiring", appended("Sources/NapCat/" + ReplyLinkHostStructureTests.switchFile, "let zz = MacEnclaveSigner()")),
            ("the block in the ceremony's state", edited(Self.ceremonyPath, "    private var nonce: [UInt8]?\n",
                                                          "    private var nonce: [UInt8]?\n    private var zz: MacKeyBlock?\n")),
            ("the block in the begin event", edited(Self.ceremonyPath,
                                                    "case begin(nonce: [UInt8], macKey: [UInt8], rotating: Bool, now: TimeInterval)",
                                                    "case begin(nonce: [UInt8], macKey: MacKeyBlock, rotating: Bool, now: TimeInterval)")),
            ("the block in the candidate", edited(Self.ceremonyPath, "    let macKey: [UInt8]\n", "    let macKey: [UInt8]\n    let zz: MacKeyBlock\n")),
            ("the block in the paired phone", edited(Self.slotPath, "    let macKey: [UInt8]\n    let fingerprint: PairingFingerprint\n",
                                                     "    let macKey: [UInt8]\n    let zz: MacKeyBlock?\n    let fingerprint: PairingFingerprint\n")),
            ("a second block in the controller", edited(Self.controllerPath, "    private var macKeyBlock: MacKeyBlock?\n",
                                                        "    private var macKeyBlock: MacKeyBlock?\n    private var spareBlock: MacKeyBlock?\n")),
            ("the block's bytes read by the model", appended(model, "func zz(_ b: MacKeyBlock) -> Int { b.enclaveBlock.count }")),
            ("the slot's block read by the model", appended(model, "func zz(_ k: PairedKeyStore) { _ = k.macKeyRead() }")),
            ("a second restore", appended(Self.slotPath, "func zz(_ e: any MacEnclave, _ b: MacKeyBlock) { _ = e.restore(b) }")),
            ("a key made outside Begin", appended(Self.controllerPath, "func zz(_ e: any MacEnclave) { _ = e.makeKey() }")),
            ("a restored key signing raw bytes elsewhere", appended(Self.signerPath, "func zz(_ k: RestoredMacKey) { _ = k.sign([1]) }")),
            ("the item's block line spelled elsewhere", appended(model, "let zz = \"mackey:\"")),
            ("an earlier builder in the controller", appended(Self.controllerPath, "let zz = ApprovalSigning.pairingPayload(nonce: n)")),
            ("an earlier domain in the ceremony", appended(Self.ceremonyPath, "let zz = ApprovalSigning.pairConfirmDomain")),
            ("the earlier payload reader in the model", appended(model, "let zz = ApprovalSigning.pairingNonce(fromPayload: p)")),
        ]
        for (name, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.macKeyFailures(mutant).isEmpty, "the lock must fail on '\(name)'")
        }
        // Over-match controls: words that only contain the pinned names, the
        // shared nonce size, and a whole-line comment naming the shapes.
        let near: Sources = appended(model, "let zzMacKeyBlocks = 1, macKeyBlockCount = 2, enclaveBlocks = 3, signed = 4, isSecureEnclaveName = 5,"
                                        + " restoreRefusedCount = 6, makeKeys = 7, n = ApprovalSigning.pairingNonceByteCount"
                                        + LidGuardStructureTests.codeOnly("\n/// never SecureEnclave here, never k.macKeyRead(), never pairingPayload"))
        #expect(near.map { $0.text } != sources.map { $0.text } && Self.macKeyFailures(near).isEmpty, "over-match: \(Self.macKeyFailures(near))")
    }
}
