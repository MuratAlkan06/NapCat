// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// F4 replies on the Mac (#371): the locks over the offer's values, beside
/// the reply records' (`CloudKitReplyRecordStructureTests`), the reply
/// wire's per-name sites (`ReplyVerifierTests`) and the signer's
/// (`PairingStructureTests` lock 13).
///
/// 1. The gate is pure and judges nothing itself: two imports; no I/O, log,
///    clock, keychain, CloudKit or character property of the system; no
///    hexadecimal literal or code point escape, a number on its pinned
///    lines alone; each wire name by its listed members alone, so no table,
///    line break or cap of the wire is spelled here.
/// 2. Pinned whole: the gate (the label and the tail its only inputs; the
///    whole tail bounded and read by the context rule, then the longest
///    drawn end, then the drawn rule again, then the digest over exactly
///    those bytes) and its value; the signer's two reply entries, their
///    paths, the signed kinds and values; the record builders, the sides
///    each field is stored on, the save and the writer's two saves.
/// 3. One construction site for the shown value and for each signed value
///    and pairing, none reached unnamed; the signed kinds in the signing
///    file alone.
/// 4. No caller: outside their files, the gate, the signer's reply entries
///    and their types are named on pinned lines alone, and nothing calls
///    the gate, the entries or the builders.
/// 5. No trap in the gate's, the signing or the record file: nothing there
///    can stop the app with a message.
///
/// Each lock is a pure function over `uncutPathSources()` and fails on each
/// of its canaries, so none can pass vacuously.
struct ReplyOfferValueStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias WholePin = DecisionSinkStructureTests.WholePin

    static let gateFile = "ReplyOfferContext.swift"
    static let signerFile = "MacSigner.swift"
    static let recordFile = RecordPath.replyRecordsFile

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }

    // MARK: - 1. The gate is pure and judges nothing itself

    /// The gate's imports, exactly.
    static let gateImports: [String] = ["import CryptoKit", "import NapCatWire"]
    /// What the gate never names: I/O, a log, a clock, a thread, the
    /// keychain, CloudKit, defaults, the alert topic, a character property
    /// of the system or a normalising call.
    static let gateBanned: String = #"\b(?:Foundation|FileManager|FileHandle|URL|Data|NSData|NSString|contentsOf|Logger|os_log|NSLog|print|"#
        + #"debugPrint|dump|Date|Clock|ContinuousClock|SuspendingClock|DispatchTime|DispatchQueue|ProcessInfo|Thread|Task|UserDefaults|"#
        + #"Keychain\w*|Sec[A-Z]\w*|kSec\w*|CK[A-Z]\w*|CloudKit|LidGuard\w*|PairedKeyStore|MacSigner|Character|CharacterSet|"#
        + #"Unicode|unicodeScalars|properties|isNewline|isWhitespace|isLetter|isNumber|isPunctuation|lowercased|uppercased|"#
        + #"precomposed\w*|decomposed\w*|normali[sz]\w*|trimming\w*|random\w*|replacing\w*)\b|\w*[Tt]opic\w*"#
    /// Each name the gate may call into, and the members it may name of it:
    /// the wire's two context rules, the shown input, the context's states,
    /// the label rule, the UTF-8 code unit's two questions and SHA-256.
    static let gateMembers: [String: Set<String>] = [
        "ReplyTextPolicy": ["contextRefusal", "shownContextRefusal"], "ReplySigning": ["offerShownInput"], "ReplyWire": ["ContextState"],
        "ApprovalProjectLabel": ["admitsOnTheWire"], "UTF8": ["isContinuation", "isASCII", "self"], "SHA256": ["hash"],
    ]
    /// Every capitalised name the gate's code spells: its own two types,
    /// the modules it imports, the wire's names above, and the standard
    /// library's plain values. A new one (a clock, a log, a store, a
    /// character type) fails.
    static let gateTypeNames: Set<String> = [
        "ApprovalProjectLabel", "Array", "Bool", "ContextState", "CryptoKit", "CustomDebugStringConvertible", "CustomReflectable",
        "CustomStringConvertible", "Int", "Mirror", "NapCatWire", "ReplyOfferContext", "ReplyOfferShown", "ReplySigning", "ReplyTextPolicy",
        "ReplyWire", "SHA256", "Sendable", "String", "UInt8", "UTF8",
    ]
    /// The gate's lines that hold a number: the tail's bound and the
    /// halving's three.
    static let gateNumberSites: [String: Int] = [
        "static let maxTailByteCount = 16_384": 1, "var low = 0": 1, "let middle = (low + high) / 2": 1, "low = middle + 1": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func gateFailures(_ sources: Sources) -> [String] {
        let gate: String = RecordPath.text(gateFile, in: sources)
        guard gate.contains("enum ReplyOfferContext {") else { return ["'enum ReplyOfferContext {' not found in \(gateFile) — the gate's locks would be vacuous"] }
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(gate) {
            let code: String = LidGuardStructureTests.codeOnly(copy)
            let imports: [String] = RecordPath.matches(#"(?m)^[ \t]*(?:@\w+[ \t]+)?import\b[^\n]*"#, in: code)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if imports != gateImports { failures.append("\(gateFile) imports \(imports) — exactly \(gateImports)") }
            let typeNames: Set<String> = Set(RecordPath.matches(#"\b[A-Z][A-Za-z0-9_]*\b"#, in: code))
            if typeNames != gateTypeNames {
                failures.append("\(gateFile) spells \(typeNames.subtracting(gateTypeNames).sorted()) and not \(gateTypeNames.subtracting(typeNames).sorted())"
                                + " — exactly its listed names")
            }
            for hit in Set(RecordPath.matches(gateBanned, in: code)).sorted() {
                failures.append("'\(hit)' in \(gateFile) — the gate is pure: no I/O, log, clock, keychain, CloudKit, topic or character property")
            }
            if RecordPath.hits(#"\b0[xXbBoO]|\\u\{"#, in: copy) {
                failures.append("a hexadecimal literal or a code point escape in \(gateFile) — the gate spells no code point")
            }
            failures += RecordPath.siteFailures(#"(?<![$\w])[0-9][0-9A-Za-z_]*"#, in: code, file: gateFile, allowed: gateNumberSites,
                                                rule: "the gate spells no cap, code point or table: a number on its pinned lines alone")
            for (name, members) in gateMembers.sorted(by: { $0.key < $1.key }) {
                let named: Int = RecordPath.matches(#"\b"# + name + #"\b"#, in: code).count
                let listed: [String] = RecordPath.matches(#"\b"# + name + #"\b\s*\.\s*\w+"#, in: code)
                    .map { String($0.split(separator: ".").last ?? "").trimmingCharacters(in: .whitespaces) }
                if listed.count != named { failures.append("'\(name)' named in \(gateFile) without a member — the gate names it by its listed members alone") }
                for member in Set(listed).subtracting(members).sorted() {
                    failures.append("'\(name).\(member)' in \(gateFile) — off the gate's list: it spells none of the wire's tables, line breaks or caps")
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theGateIsPureAndSpellsNoCodePointTableOrCap() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.gateFailures(sources).isEmpty, "\(Self.gateFailures(sources))")
        let gate = Self.gateFile
        let mutants: [(String, Sources)] = [
            ("Foundation imported", Self.mutate(sources, gate) { "import Foundation\n" + $0 }),
            ("a log line", Self.mutate(sources, gate) { $0 + "\nlet zz = Logger(subsystem: \"a\", category: \"b\")" }),
            ("a clock read", Self.mutate(sources, gate) { $0 + "\nlet zz = Date()" }),
            ("a keychain read", Self.mutate(sources, gate) { $0 + "\nlet zz = " + "Sec" + "ItemCopyMatching" }),
            ("a CloudKit name", Self.mutate(sources, gate) { $0 + "\nlet zz: CKRecord? = nil" }),
            ("the topic handed in", Self.mutate(sources, gate) { $0 + "\nfunc zz(topic: String) {}" }),
            ("a character property", Self.mutate(sources, gate) { $0 + "\nlet zz = Character(\"a\").isNewline" }),
            ("a scalar's properties", Self.mutate(sources, gate) { $0 + "\nlet zz = Unicode.Scalar(65)!.properties" }),
            ("a refused code point spelled", Self.mutate(sources, gate) { $0 + "\nlet zz: UInt32 = 0x202E" }),
            ("a code point escape", Self.mutate(sources, gate) { $0 + "\nlet zz = \"\\u{202E}\"" }),
            ("a cap spelled", Self.mutate(sources, gate) { $0 + "\nlet zz = 4_096" }),
            ("the tail's bound changed", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "static let maxTailByteCount = 16_384", with: "static let maxTailByteCount = 16_385") }),
            ("the wire's line breaks named", Self.mutate(sources, gate) { $0 + "\nlet zz = ReplyTextPolicy.shownContextLineBreaks" }),
            ("the wire's table named", Self.mutate(sources, gate) { $0 + "\nlet zz = ReplyTextPolicy.refusedRanges" }),
            ("a drawn cap named", Self.mutate(sources, gate) { $0 + "\nlet zz = ReplyTextPolicy.maxShownContextByteCount" }),
            ("the wire aliased", Self.mutate(sources, gate) { $0 + "\ntypealias ZZ = ReplyTextPolicy" }),
            ("the label normalised by the rule", Self.mutate(sources, gate) { $0 + "\nlet zz = ApprovalProjectLabel.accepts(\"a\")" }),
            ("a byte dropped by its value", Self.mutate(sources, gate) { $0 + "\nlet zz = [UInt8]().filter { $0 != 27 }" }),
            ("another wire type named", Self.mutate(sources, gate) { $0 + "\nlet zz = ApprovalFloorTopic.self" }),
            ("a string's scalars read", Self.mutate(sources, gate) { $0 + "\nlet zz = String().unicodeScalars" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.gateFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: names that only contain a banned word, and a
        // whole-line comment naming them.
        #expect(Self.gateFailures(Self.mutate(sources, gate) {
            $0 + "\nlet zzDates = low, printedCount = high, dataSet = low, a$0 = high"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never Date(), never 0x202E, never ReplyTextPolicy.refusedRanges")
        }).isEmpty, "over-match: names that only contain a banned word, and a whole-line comment")
    }

    // MARK: - 2. Pinned whole

    /// The shown value, whole: four values and one initializer private to
    /// the gate's file; it prints and reflects as its type's name.
    static let shownWhole: String = [
        "import NapCatWire",
        "struct ReplyOfferShown: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let label: [UInt8]", "let context: [UInt8]", "let contextState: ReplyWire.ContextState", "let digest: [UInt8]",
        "fileprivate init(label: [UInt8], context: [UInt8], contextState: ReplyWire.ContextState, digest: [UInt8]) {",
        "self.label = label", "self.context = context", "self.contextState = contextState", "self.digest = digest", "}",
        #"var description: String { "ReplyOfferShown" }"#, "var debugDescription: String { description }",
        "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }", "}",
    ].joined(separator: " ")
    /// The gate, whole: the label and the tail its only inputs; the label
    /// kept as it stands or not at all; the whole tail bounded and read by
    /// the context rule, then its longest end the drawn rule accepts, then
    /// that rule on the end again; the digest over exactly those bytes.
    static let gateWhole: String = [
        "}", "enum ReplyOfferContext {", "static let maxTailByteCount = 16_384",
        "static func shown(label: [UInt8], tail: [UInt8]) -> ReplyOfferShown? {", "let kept: [UInt8] = keeps(label: label) ? label : []",
        "let end = context(of: tail)",
        "guard let input = ReplySigning.offerShownInput(label: kept, context: end.bytes, contextState: end.state) else { return nil }",
        "return ReplyOfferShown(label: kept, context: end.bytes, contextState: end.state, digest: Array(SHA256.hash(data: input)))", "}",
        "static func keeps(label: [UInt8]) -> Bool {",
        "label.allSatisfy(UTF8.isASCII) && ApprovalProjectLabel.admitsOnTheWire(String(decoding: label, as: UTF8.self))", "}",
        "static func context(of tail: [UInt8]) -> (bytes: [UInt8], state: ReplyWire.ContextState) {",
        "guard !tail.isEmpty, tail.count <= maxTailByteCount, ReplyTextPolicy.contextRefusal(tail) == nil,",
        "let end = longestShownEnd(of: tail), ReplyTextPolicy.shownContextRefusal(end) == nil else { return ([], .suppressed) }",
        "return (end, end.count == tail.count ? .shown : .cut)", "}", "static func longestShownEnd(of tail: [UInt8]) -> [UInt8]? {",
        "let starts: [Int] = tail.indices.filter { !UTF8.isContinuation(tail[$0]) }", "var low = 0", "var high = starts.count",
        "while low < high {", "let middle = (low + high) / 2",
        "if ReplyTextPolicy.shownContextRefusal(Array(tail[starts[middle]...])) == nil {", "high = middle", "} else {", "low = middle + 1",
        "}", "}", "return low < starts.count ? Array(tail[starts[low]...]) : nil", "}", "}",
    ].joined(separator: " ")
    /// What the Mac signs: the self-test, an offer and a status, each
    /// message the wire's own over exactly the values, under the signer's
    /// own pairing.
    static let signableWhole: String = [
        "}", "enum MacSignable: Sendable {", "case selfTest(nonce: [UInt8])", "case offer(ReplyOfferTerms, SlotPairing)",
        "case status(ReplyStatusTerms, SlotPairing)", "var message: [UInt8]? {", "switch self {",
        "case .selfTest(let nonce): return PairingV2.selfTestMessage(nonce: nonce)", "case .offer(let terms, let pairing):",
        "return ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,",
        "kind: terms.kind, minted: terms.minted, expires: terms.expires, shown: terms.shown.digest)",
        "case .status(let terms, let pairing):",
        "return ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,",
        "code: terms.code, time: terms.time, replyDigest: terms.reply)", "}", "}", "}",
    ].joined(separator: " ")
    /// What signing an offer or a status came to.
    static let signedWhole: String = [
        "}", "enum MacSigned<Value: Sendable>: Sendable {", "case signed(Value)", "case refused(MacSignerRefusal)", "}",
    ].joined(separator: " ")
    /// The offer's entry: one read of the slot, the pairing from that read,
    /// a refusal logged by its code. No pairing, key or digest is handed in.
    static let signOfferWhole: String = [
        "}", "func signOffer(_ terms: ReplyOfferTerms) -> MacSigned<SignedReplyOffer> {",
        "let outcome: MacSigned<SignedReplyOffer> = switch keys.macKeyRead() {",
        "case .paired(let block, let phone): Self.offer(terms, under: SlotPairing(phone), with: block, enclave: enclave)",
        "case .unsigned(let reading): .refused(Self.refusal(reading))", "}", "if case .refused(let refusal) = outcome { audit(refusal) }",
        "return outcome", "}",
    ].joined(separator: " ")
    /// The status's entry, as the offer's.
    static let signStatusWhole: String = [
        "}", "func signStatus(_ terms: ReplyStatusTerms) -> MacSigned<SignedReplyStatus> {",
        "let outcome: MacSigned<SignedReplyStatus> = switch keys.macKeyRead() {",
        "case .paired(let block, let phone): Self.status(terms, under: SlotPairing(phone), with: block, enclave: enclave)",
        "case .unsigned(let reading): .refused(Self.refusal(reading))", "}", "if case .refused(let refusal) = outcome { audit(refusal) }",
        "return outcome", "}",
    ].joined(separator: " ")
    /// The offer's path: the values checked before the enclave is asked,
    /// the one signing path, then the signed offer, built after the
    /// signature alone.
    static let offerPathWhole: String = [
        "}", "private static func offer(_ terms: ReplyOfferTerms, under pairing: SlotPairing?, with block: MacKeyBlock,",
        "enclave: any MacEnclave) -> MacSigned<SignedReplyOffer> {",
        "guard let pairing, SignedReplyOffer.fits(terms, pairing: pairing) else { return .refused(.messageRefused) }",
        "switch signature(of: .offer(terms, pairing), with: block, enclave: enclave) {", "case .signed(let signature):",
        "guard let offer = SignedReplyOffer(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }",
        "return .signed(offer)", "case .refused(let refusal):", "return .refused(refusal)", "}", "}",
    ].joined(separator: " ")
    /// The status's path, as the offer's.
    static let statusPathWhole: String = [
        "}", "private static func status(_ terms: ReplyStatusTerms, under pairing: SlotPairing?, with block: MacKeyBlock,",
        "enclave: any MacEnclave) -> MacSigned<SignedReplyStatus> {",
        "guard let pairing, SignedReplyStatus.fits(terms, pairing: pairing) else { return .refused(.messageRefused) }",
        "switch signature(of: .status(terms, pairing), with: block, enclave: enclave) {", "case .signed(let signature):",
        "guard let status = SignedReplyStatus(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }",
        "return .signed(status)", "case .refused(let refusal):", "return .refused(refusal)", "}", "}",
    ].joined(separator: " ")
    /// The pairing digest of one read's two keys, made in the signing file
    /// alone.
    static let slotPairingWhole: String = [
        "}", "struct SlotPairing: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let digest: [UInt8]", "fileprivate init?(_ phone: PairedPhone) {",
        "guard let input = PairingV2.pairingDigestInput(phoneKey: phone.publicKey, macKey: phone.macKey) else { return nil }",
        "digest = Array(SHA256.hash(data: input))", "}", #"var description: String { "SlotPairing" }"#,
        "var debugDescription: String { description }", "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }",
        "}",
    ].joined(separator: " ")
    /// The offer's terms: no pairing, no signature.
    static let offerTermsWhole: String = [
        "}", "struct ReplyOfferTerms: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let slot: ReplySlotID", "let kind: ReplyWire.OfferKind", "let minted: Int", "let expires: Int", "let shown: ReplyOfferShown",
        #"var description: String { "ReplyOfferTerms" }"#, "var debugDescription: String { description }",
        "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }", "}",
    ].joined(separator: " ")
    /// The status's terms: no pairing, no signature.
    static let statusTermsWhole: String = [
        "}", "struct ReplyStatusTerms: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let slot: ReplySlotID", "let code: ReplyWire.StatusCode", "let time: Int", "let reply: [UInt8]",
        #"var description: String { "ReplyStatusTerms" }"#, "var debugDescription: String { description }",
        "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }", "}",
    ].joined(separator: " ")
    /// The signed offer: its bounds, the shown digest over exactly its
    /// bytes, one initializer private to the signing file; not `Codable`.
    static let signedOfferWhole: String = [
        "}", "struct SignedReplyOffer: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let slot: ReplySlotID", "let kind: ReplyWire.OfferKind", "let minted: Int", "let expires: Int", "let pairing: [UInt8]",
        "let label: [UInt8]", "let context: [UInt8]", "let contextState: ReplyWire.ContextState", "let shown: [UInt8]",
        "let signature: [UInt8]",
        "static func fits(pairing: [UInt8], label: [UInt8], context: [UInt8], contextState: ReplyWire.ContextState, minted: Int,",
        "expires: Int) -> Bool {", "pairing.count == ApprovalSigning.digestByteCount && ReplyOfferContext.keeps(label: label)",
        "&& context.count <= ReplyTextPolicy.maxShownContextByteCount && (contextState != .suppressed || context.isEmpty)",
        "&& ReplyWire.isOfferLifetimeValid(minted: minted, expires: expires) && expires <= ReplyClock.latestWall", "}",
        "static func fits(_ terms: ReplyOfferTerms, pairing: SlotPairing) -> Bool {", "let shown: ReplyOfferShown = terms.shown",
        "guard let input = ReplySigning.offerShownInput(label: shown.label, context: shown.context, contextState: shown.contextState),",
        "Array(SHA256.hash(data: input)) == shown.digest else { return false }",
        "return fits(pairing: pairing.digest, label: shown.label, context: shown.context, contextState: shown.contextState,",
        "minted: terms.minted, expires: terms.expires)", "}",
        "fileprivate init?(_ terms: ReplyOfferTerms, pairing: SlotPairing, signature: [UInt8]) {",
        "guard Self.fits(terms, pairing: pairing), signature.count == ApprovalSigning.signatureByteCount else { return nil }",
        "slot = terms.slot", "kind = terms.kind", "minted = terms.minted", "expires = terms.expires", "self.pairing = pairing.digest",
        "label = terms.shown.label", "context = terms.shown.context", "contextState = terms.shown.contextState",
        "shown = terms.shown.digest", "self.signature = signature", "}", #"var description: String { "SignedReplyOffer" }"#,
        "var debugDescription: String { description }", "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }",
        "}",
    ].joined(separator: " ")
    /// The signed status: its bounds, one initializer private to the
    /// signing file; not `Codable`.
    static let signedStatusWhole: String = [
        "}", "struct SignedReplyStatus: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {",
        "let slot: ReplySlotID", "let time: Int", "let pairing: [UInt8]", "let code: ReplyWire.StatusCode", "let reply: [UInt8]",
        "let signature: [UInt8]", "static func fits(pairing: [UInt8], code: ReplyWire.StatusCode, time: Int, reply: [UInt8]) -> Bool {",
        "pairing.count == ApprovalSigning.digestByteCount && code.allowsReply(byteCount: reply.count) && time >= 0",
        "&& time <= ReplyClock.latestWall", "}", "static func fits(_ terms: ReplyStatusTerms, pairing: SlotPairing) -> Bool {",
        "fits(pairing: pairing.digest, code: terms.code, time: terms.time, reply: terms.reply)", "}",
        "fileprivate init?(_ terms: ReplyStatusTerms, pairing: SlotPairing, signature: [UInt8]) {",
        "guard Self.fits(terms, pairing: pairing), signature.count == ApprovalSigning.signatureByteCount else { return nil }",
        "slot = terms.slot", "time = terms.time", "self.pairing = pairing.digest", "code = terms.code", "reply = terms.reply",
        "self.signature = signature", "}", #"var description: String { "SignedReplyStatus" }"#,
        "var debugDescription: String { description }", "var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }",
        "}",
    ].joined(separator: " ")
    /// The offer record's builder: a signed offer alone.
    static let offerRecordWhole: String = [
        "}", "static func makeOfferRecord(_ offer: SignedReplyOffer) -> CKRecord? {",
        "guard let name = ReplyWire.name(of: .offer(slot: offer.slot.bytes)), !offer.pairing.isEmpty, !offer.signature.isEmpty,",
        "isWireTime(offer.minted), isWireTime(offer.expires),",
        "offer.contextState != .suppressed || offer.context.isEmpty else { return nil }",
        "let record = CKRecord(recordType: ReplyWire.RecordType.offer.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))",
        "for field in ReplyWire.OfferField.allCases {",
        "store(offerValue(field, of: offer), as: field.rawValue, encrypted: ReplyWire.encryptedOfferFields.contains(field), in: record)",
        "}", "return record", "}",
    ].joined(separator: " ")
    /// The status record's builder: a signed status alone.
    static let statusRecordWhole: String = [
        "}", "static func makeStatusRecord(_ status: SignedReplyStatus) -> CKRecord? {",
        "guard let name = ReplyWire.name(of: .status(slot: status.slot.bytes)), !status.pairing.isEmpty, !status.signature.isEmpty,",
        "isWireTime(status.time) else { return nil }",
        "let record = CKRecord(recordType: ReplyWire.RecordType.status.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))",
        "for field in ReplyWire.StatusField.allCases {",
        "store(statusValue(field, of: status), as: field.rawValue, encrypted: ReplyWire.encryptedStatusFields.contains(field), in: record)",
        "}", "return record", "}",
    ].joined(separator: " ")
    /// Each field on the side the wire lists, and on no other.
    static let storeWhole: String = [
        "}", "private static func store(_ value: CKRecordValue?, as key: String, encrypted: Bool, in record: CKRecord) {",
        "guard let value else { return }", "if encrypted {", "record.encryptedValues[key] = value", "} else {", "record[key] = value", "}",
        "}",
    ].joined(separator: " ")
    /// The save, create-only, whole.
    static let createWhole: String = [
        "}", "static func makeCreateOperation(_ record: CKRecord, completion: @escaping @Sendable (ReplyRecordSave) -> Void)",
        "-> CKModifyRecordsOperation {", "let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)",
        "operation.savePolicy = .ifServerRecordUnchanged", "operation.isAtomic = true", "let configuration = CKOperation.Configuration()",
        "configuration.qualityOfService = .userInitiated", "configuration.isLongLived = false",
        "configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout",
        "configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout", "operation.configuration = configuration",
        "let saved = CreateResult()", "operation.perRecordSaveBlock = { _, result in saved.note(result.map { _ in () }) }",
        "operation.modifyRecordsResultBlock = { batch in", "guard let outcome = saved.finish(batch: batch) else { return }",
        "completion(outcome)", "}", "return operation", "}",
    ].joined(separator: " ")
    /// The writer's two saves, whole: a signed value, its record, the save.
    static let saveOfferWhole: String = [
        "let database: any ReplyRecordDatabase",
        "func save(_ offer: SignedReplyOffer, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {",
        "guard let record = CloudKitReplyRecords.makeOfferRecord(offer) else { return completion(.failed) }",
        "database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))", "}",
    ].joined(separator: " ")
    static let saveStatusWhole: String = [
        "}", "func save(_ status: SignedReplyStatus, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {",
        "guard let record = CloudKitReplyRecords.makeStatusRecord(status) else { return completion(.failed) }",
        "database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))", "}",
    ].joined(separator: " ")

    static let pins: [WholePin] = [
        (gateFile, #"\bstruct\s+ReplyOfferShown\b"#, shownWhole), (gateFile, #"\benum\s+ReplyOfferContext\b"#, gateWhole),
        (signerFile, #"\benum\s+MacSignable\b"#, signableWhole), (signerFile, #"\benum\s+MacSigned\b"#, signedWhole),
        (signerFile, #"\bfunc\s+signOffer\b"#, signOfferWhole), (signerFile, #"\bfunc\s+signStatus\b"#, signStatusWhole),
        (signerFile, #"\bfunc\s+offer\b"#, offerPathWhole), (signerFile, #"\bfunc\s+status\b"#, statusPathWhole),
        (signerFile, #"\bstruct\s+SlotPairing\b"#, slotPairingWhole), (signerFile, #"\bstruct\s+ReplyOfferTerms\b"#, offerTermsWhole),
        (signerFile, #"\bstruct\s+ReplyStatusTerms\b"#, statusTermsWhole), (signerFile, #"\bstruct\s+SignedReplyOffer\b"#, signedOfferWhole),
        (signerFile, #"\bstruct\s+SignedReplyStatus\b"#, signedStatusWhole),
        (recordFile, #"\bfunc\s+makeOfferRecord\b"#, offerRecordWhole), (recordFile, #"\bfunc\s+makeStatusRecord\b"#, statusRecordWhole),
        (recordFile, #"\bfunc\s+store\b"#, storeWhole), (recordFile, #"\bfunc\s+makeCreateOperation\b"#, createWhole),
        (recordFile, #"\bfunc\s+save\s*\(\s*_\s+offer\b"#, saveOfferWhole), (recordFile, #"\bfunc\s+save\s*\(\s*_\s+status\b"#, saveStatusWhole),
    ]

    @Test func theOfferValuesArePinnedWhole() throws {
        let sources = try RecordPath.uncutPathSources()
        let failures: [String] = DecisionSinkStructureTests.wholeFailures(sources, Self.pins)
        #expect(failures.isEmpty, "\(failures)")
        func changed(_ file: String, _ old: String, _ new: String) -> (String, Sources) {
            #expect(RecordPath.text(file, in: sources).contains(old), "vacuity: '\(old.prefix(60))' is in \(file)")
            return ("\(file): \(old.prefix(40))", Self.mutate(sources, file) { $0.replacingOccurrences(of: old, with: new) })
        }
        let gate = Self.gateFile
        let signer = Self.signerFile
        let record = Self.recordFile
        let mutants: [(String, Sources)] = [
            changed(gate, "static func shown(label: [UInt8], tail: [UInt8]) -> ReplyOfferShown? {",
                    "static func shown(label: [UInt8], tail: [UInt8], topic: [UInt8]) -> ReplyOfferShown? {"),
            changed(gate, "tail.count <= maxTailByteCount, ReplyTextPolicy.contextRefusal(tail) == nil,",
                    "tail.count <= maxTailByteCount,"),
            changed(gate, "let end = longestShownEnd(of: tail), ReplyTextPolicy.shownContextRefusal(end) == nil else",
                    "let end = longestShownEnd(of: tail) else"),
            changed(gate, "return (end, end.count == tail.count ? .shown : .cut)", "return (end, .shown)"),
            changed(gate, "context: end.bytes, contextState: end.state) else { return nil }", "context: tail, contextState: end.state) else { return nil }"),
            changed(gate, "    fileprivate init(label: [UInt8]", "    init(label: [UInt8]"),
            changed(gate, "let kept: [UInt8] = keeps(label: label) ? label : []", "let kept: [UInt8] = label"),
            changed(signer, "case .paired(let block, let phone): Self.offer(terms, under: SlotPairing(phone), with: block, enclave: enclave)",
                    "case .paired(let block, _): Self.offer(terms, under: pairing, with: block, enclave: enclave)"),
            changed(signer, "    func signOffer(_ terms: ReplyOfferTerms) -> MacSigned<SignedReplyOffer> {\n",
                    "    func signOffer(_ terms: ReplyOfferTerms) -> MacSigned<SignedReplyOffer> {\n        _ = keys.macKeyRead()\n"),
            changed(signer, "guard let pairing, SignedReplyOffer.fits(terms, pairing: pairing) else { return .refused(.messageRefused) }",
                    "guard let pairing else { return .refused(.messageRefused) }"),
            changed(signer, "    fileprivate init?(_ terms: ReplyOfferTerms", "    init?(_ terms: ReplyOfferTerms"),
            changed(signer, "    fileprivate init?(_ phone: PairedPhone) {", "    init?(_ phone: PairedPhone) {"),
            changed(signer, "struct SignedReplyOffer: Sendable, CustomStringConvertible", "struct SignedReplyOffer: Sendable, Codable, CustomStringConvertible"),
            changed(signer, "&& ReplyWire.isOfferLifetimeValid(minted: minted, expires: expires) && expires <= ReplyClock.latestWall",
                    "&& expires <= ReplyClock.latestWall"),
            changed(signer, #"var description: String { "SignedReplyStatus" }"#, #"var description: String { "\(signature)" }"#),
            changed(record, "static func makeOfferRecord(_ offer: SignedReplyOffer) -> CKRecord? {", "static func makeOfferRecord(_ offer: ReplyOfferFields) -> CKRecord? {"),
            changed(record, "            record.encryptedValues[key] = value\n", "            record[key] = value\n"),
            changed(record, "    func save(_ status: SignedReplyStatus, completion:", "    func save(_ status: ReplyStatusFields, completion:"),
            changed(record, "operation.savePolicy = .ifServerRecordUnchanged", "operation.savePolicy = .allKeys"),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!DecisionSinkStructureTests.wholeFailures(mutant, Self.pins).isEmpty, "canary '\(name)' must fail the lock")
        }
        // A second declaration of a pinned name fails too, as does the same
        // body under another name.
        let doubled: Sources = Self.mutate(sources, signer) { $0 + "\nenum ZZ { func signOffer() {} }" }
        #expect(!DecisionSinkStructureTests.wholeFailures(doubled, Self.pins).isEmpty, "a second signOffer")
    }

    // MARK: - 3. One construction site each

    static let shownConstruction =
        "return ReplyOfferShown(label: kept, context: end.bytes, contextState: end.state, digest: Array(SHA256.hash(data: input)))"
    static let offerConstruction =
        "guard let offer = SignedReplyOffer(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }"
    static let statusConstruction =
        "guard let status = SignedReplyStatus(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }"
    static let offerPairing = "case .paired(let block, let phone): Self.offer(terms, under: SlotPairing(phone), with: block, enclave: enclave)"
    static let statusPairing = "case .paired(let block, let phone): Self.status(terms, under: SlotPairing(phone), with: block, enclave: enclave)"
    /// Each type built at its one line, in its one file; never elsewhere.
    static let constructions: [(type: String, file: String, line: String)] = [
        ("ReplyOfferShown", gateFile, shownConstruction), ("SignedReplyOffer", signerFile, offerConstruction),
        ("SignedReplyStatus", signerFile, statusConstruction), ("SlotPairing", signerFile, offerPairing),
        ("SlotPairing", signerFile, statusPairing),
    ]
    /// In the signing file, the signed kinds of `MacSignable` are read in
    /// its message alone and built on the two paths' lines alone, each from
    /// the pairing of that path's one read; the paths are named by their
    /// entries alone.
    static let signedKindSites: [String: Int] = [
        "case .offer(let terms, let pairing):": 1, "case .status(let terms, let pairing):": 1,
        "switch signature(of: .offer(terms, pairing), with: block, enclave: enclave) {": 1,
        "switch signature(of: .status(terms, pairing), with: block, enclave: enclave) {": 1,
        offerPairing: 1, statusPairing: 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func constructionFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                for type in Set(constructions.map(\.type)).sorted() {
                    var allowed: [String: Int] = [:]
                    for site in constructions where site.type == type && site.file == name { allowed[site.line, default: 0] += 1 }
                    failures += RecordPath.siteFailures(RecordPath.constructionPattern(type), in: copy, file: name, allowed: allowed,
                                                        rule: "\(type) is built at its one site alone")
                    failures += RecordPath.siteFailures(RecordPath.indirectConstructionPattern(type), in: copy, file: name, allowed: [:],
                                                        rule: "no file reaches \(type)'s initializer unnamed")
                }
                if name == signerFile {
                    failures += RecordPath.siteFailures(#"\.\s*(?:offer|status)\s*\("#, in: copy, file: name, allowed: signedKindSites,
                                                        rule: "the signed kinds are built on the signer's two paths alone")
                }
                failures += RecordPath.siteFailures(#"\bsign\s*\(\s*\.\s*(?:offer|status)\b"#, in: copy, file: name, allowed: [:],
                                                    rule: "the generic signature is never handed a reply kind")
            }
        }
        for site in constructions where !RecordPath.text(site.file, in: sources).contains(site.line) {
            failures.append("'\(site.line.prefix(60))' is not in \(site.file) — the construction lock would be vacuous")
        }
        return RecordPath.unique(failures)
    }

    @Test func eachValueIsBuiltAtItsOneSite() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.constructionFailures(sources).isEmpty, "\(Self.constructionFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("a shown value built in the signer", Self.mutate(sources, Self.signerFile) {
                $0 + "\nlet zz = ReplyOfferShown(label: [], context: [], contextState: .suppressed, digest: [])" }),
            ("a second shown value in the gate", Self.mutate(sources, Self.gateFile) {
                $0 + "\nlet zz = ReplyOfferShown.init(label: [], context: [], contextState: .suppressed, digest: [])" }),
            ("the shown value extended", Self.mutate(sources, Self.gateFile) { $0 + "\nextension ReplyOfferShown { static let zz = 1 }" }),
            ("a signed offer built with no signature", Self.mutate(sources, Self.signerFile) {
                $0 + "\nlet zz = SignedReplyOffer(t, pairing: p, signature: [])" }),
            ("a signed status built in the record file", Self.mutate(sources, Self.recordFile) {
                $0 + "\nlet zz = SignedReplyStatus(t, pairing: p, signature: s)" }),
            ("the signed offer's initializer unapplied", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nlet zz = SignedReplyOffer.init" }),
            ("the signed status aliased", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\ntypealias ZZ = SignedReplyStatus" }),
            ("a pairing made from a caller's phone", Self.mutate(sources, Self.signerFile) { $0 + "\nfunc zz(p: PairedPhone) -> Any? { SlotPairing(p) }" }),
            ("an offer kind built off the paths", Self.mutate(sources, Self.signerFile) { $0 + "\nfunc zz(t: T, p: P) -> MacSignable { .offer(t, p) }" }),
            ("a status kind handed to the generic signature", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = signer.sign(.status(t, p))" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.constructionFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: a record name built from a slot (`.offer(slot:`),
        // names that only contain the types', and a whole-line comment.
        #expect(Self.constructionFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet zz = ReplyWire.name(of: .offer(slot: s)), signedReplyOfferCount = 1, zzSlotPairings = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never SignedReplyOffer(…), never .offer(t, p)")
        }).isEmpty)
    }

    // MARK: - 4. The callers, each on its pinned line

    /// The gate's names outside its file: the signer's terms and its label
    /// check alone.
    // AMENDED (#388, deliberate): and the offer flow's three lines: its one
    // call of the gate, and the two functions that take what it gave (was:
    // the signer's lines alone).
    static let gateNameSites: [String: [String: Int]] = [
        signerFile: ["let shown: ReplyOfferShown": 1, "let shown: ReplyOfferShown = terms.shown": 1,
                     "pairing.count == ApprovalSigning.digestByteCount && ReplyOfferContext.keeps(label: label)": 1],
        flowFile: [ReplyOfferFlowStructureTests.gateLine: 1, "func offer(on link: ReplyLinkID, showing shown: ReplyOfferShown?) {": 1,
                   "func signInTurn(_ slot: ReplySlotID, minted: Int, expires: Int, _ shown: ReplyOfferShown) {": 1],
    ]
    /// #388: the offer flow's file, the one caller of the gate and of the
    /// offer's signature.
    static let flowFile = ReplyOfferFlowStructureTests.file
    /// The signer's reply names outside its file: the record file's two
    /// builders, their two field readers and the writer's two saves, each
    /// naming a signed value.
    // AMENDED (#388, deliberate): and the status desk's five lines: the
    // status's terms built once, held and handed to the one signature, and
    // the one signed status (was: the record file's six lines alone).
    // AMENDED (#388, deliberate): and the offer flow's two: the one offer's
    // signature with its terms, and the signed offer's one hand-over (was:
    // no offer signed).
    static let signerNameSites: [String: [String: Int]] = [
        recordFile: ["static func makeOfferRecord(_ offer: SignedReplyOffer) -> CKRecord? {": 1,
                     "static func offerValue(_ field: ReplyWire.OfferField, of offer: SignedReplyOffer) -> CKRecordValue? {": 1,
                     "static func makeStatusRecord(_ status: SignedReplyStatus) -> CKRecord? {": 1,
                     "static func statusValue(_ field: ReplyWire.StatusField, of status: SignedReplyStatus) -> CKRecordValue? {": 1,
                     "func save(_ offer: SignedReplyOffer, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {": 1,
                     "func save(_ status: SignedReplyStatus, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {": 1],
        deskFile: ["var held: ReplyStatusTerms?": 1, "var signed: SignedReplyStatus?": 1,
                   "slots[slot]?.held = ReplyStatusTerms(slot: slot, code: Self.wireCode(code), time: clock().wall, reply: reply)": 1,
                   "private func sign(_ slot: ReplySlotID, _ terms: ReplyStatusTerms) {": 1,
                   "let answer = signer.signStatus(terms)": 1],
        // The signature's line names the entry and its terms.
        flowFile: [ReplyOfferFlowStructureTests.signLine: 2, "private func submit(_ offer: SignedReplyOffer, from count: Int) {": 1],
    ]
    /// #388: the status desk's file, the one caller of the status's entry.
    static let deskFile = "ReplyStatusDesk.swift"
    static let gateNames = #"\b(?:ReplyOfferContext|ReplyOfferShown)\b"#
    static let signerNames = #"\b(?:signOffer|signStatus|ReplyOfferTerms|ReplyStatusTerms|SignedReplyOffer|SignedReplyStatus|SlotPairing|MacSigned|MacSignable)\b"#

    /// `sources`: `uncutPathSources()`.
    static func callerFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                if name != gateFile {
                    failures += RecordPath.siteFailures(gateNames, in: copy, file: name, allowed: gateNameSites[name] ?? [:],
                                                        rule: "the offer flow calls the gate, on one line: its names stand outside its file there and on the signer's pinned lines alone")
                }
                if name != signerFile {
                    failures += RecordPath.siteFailures(signerNames, in: copy, file: name, allowed: signerNameSites[name] ?? [:],
                                                        rule: "the signer's reply entries and values stand on the record file's, the status desk's and the offer flow's pinned lines alone: one status signature, one offer's")
                }
            }
        }
        for (file, lines) in gateNameSites.merging(signerNameSites, uniquingKeysWith: { $0.merging($1) { $0 + $1 } }) {
            for line in lines.keys where !RecordPath.text(file, in: sources).contains(line) {
                failures.append("'\(line.prefix(60))' is not in \(file) — the callers' lock would be vacuous")
            }
        }
        return RecordPath.unique(failures)
    }

    // AMENDED (#388, deliberate): the status desk's one signature and the
    // lines that hold its values (was: nothing calls the signer's reply
    // entries). AMENDED (#388, deliberate): and the offer flow's one call of
    // the gate and its one signature (was: nothing calls the gate, and
    // nothing signs an offer).
    @Test func theGateTheSignersReplyEntriesAndTheBuildersAreCalledOnPinnedLinesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.callerFailures(sources).isEmpty, "\(Self.callerFailures(sources))")
        #expect(CloudKitReplyRecordStructureTests.unwiredFailures(sources).isEmpty, "the record file's builders and writer: named on pinned lines alone")
        let mutants: [(String, Sources)] = [
            ("the app runs the gate", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = ReplyOfferContext.shown(label: [], tail: [])" }),
            ("the table holds a shown value", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nlet zz: ReplyOfferShown? = nil" }),
            ("the toggle signs an offer", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signOffer(t) }" }),
            ("the controller signs a status", Self.mutate(sources, PairingStructureTests.controllerFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signStatus(t) }" }),
            ("a channel source holds a signed offer", Self.mutate(sources, ApprovalChannelStructureTests.serverPath) {
                $0 + "\nlet zz: SignedReplyOffer? = nil" }),
            ("a second status signature in the desk", Self.mutate(sources, Self.deskFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signStatus(t) }" }),
            ("an offer signed in the desk", Self.mutate(sources, Self.deskFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signOffer(t) }" }),
            ("a second offer signature in the flow", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signOffer(t) }" }),
            ("a status signed in the flow", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(s: MacSigner, t: T) { _ = s.signStatus(t) }" }),
            ("another member of the gate in the flow", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(_ t: [UInt8]) -> Bool { ReplyOfferContext.keeps(label: t) }" }),
            ("the flow keeps a shown value", Self.mutate(sources, Self.flowFile) { $0 + "\nvar zz: ReplyOfferShown? = nil" }),
            ("the record file names the terms", Self.mutate(sources, Self.recordFile) { $0 + "\nfunc zz(_ t: ReplyOfferTerms) {}" }),
            ("the verifier takes the signer's answer", Self.mutate(sources, "ReplyVerifier.swift") { $0 + "\nfunc zz(_ a: MacSigned<Int>) {}" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.callerFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        #expect(Self.callerFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet zzSignOffer = 1, replyOfferShownCount = 2, signedReplyOffers = 3"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplyOfferContext.shown(…), never signOffer(…)")
        }).isEmpty)
    }

    // MARK: - 5. No trap

    static let trapNames = #"\b(?:fatalError|precondition|preconditionFailure|assert|assertionFailure)\b"#

    /// `sources`: `uncutPathSources()`.
    static func trapFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for file in [gateFile, signerFile, recordFile] {
            let text = RecordPath.text(file, in: sources)
            if text.isEmpty { failures.append("\(file) is missing — the trap lock would be vacuous") }
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(trapNames, in: LidGuardStructureTests.codeOnly(copy), file: file, allowed: [:],
                                                    rule: "no trap, assertion or precondition: nothing here stops the app with a message")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func noTrapInTheGateTheSigningOrTheRecordFile() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.trapFailures(sources).isEmpty, "\(Self.trapFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("a precondition naming a value", Self.mutate(sources, Self.gateFile) { $0 + "\nfunc zz(t: [UInt8]) { precondition(t.isEmpty, \"\\(t)\") }" }),
            ("a fatal error in the signer", Self.mutate(sources, Self.signerFile) { $0 + "\nfunc zz() -> Never { fatalError(\"x\") }" }),
            ("an assertion in the record file", Self.mutate(sources, Self.recordFile) { $0 + "\nfunc zz() { assert(true) }" }),
        ]
        for (name, mutant) in mutants {
            #expect(!Self.trapFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        #expect(Self.trapFailures(Self.mutate(sources, Self.gateFile) {
            $0 + "\nlet zzAsserted = 1" + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never fatalError(…)")
        }).isEmpty)
    }
}
