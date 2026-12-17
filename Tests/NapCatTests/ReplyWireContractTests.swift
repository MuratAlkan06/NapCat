// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import NapCatWire
import Testing

// MARK: - BEGIN REPLY WIRE CONTRACT
// This region is byte-identical in Tests/NapCatTests/ReplyWireContractTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/ReplyWireContractTests.swift: the Mac's
// `ReplyWireContractTwinTests` compares the two, so both devices pin the same
// records, names, tokens and lifetime of the one shared contract
// (NapCatWire's `ReplyWire`).

/// The reply wire's record contract (#357), pinned on BOTH devices: the
/// record types, the field sets and which fields are encrypted, the closed
/// tokens and their strict reading, the record names and their strict
/// reading, the offer's lifetime, and the shape each record's fields take
/// in CloudKit (#362: `recordShapes`, which each device's record reader and
/// writer tests run from). Every token and name is read byte for byte:
/// another case, a space, a line break or a combining mark is another
/// value, and is refused.
@Suite struct ReplyWireContractTests {
    // MARK: Constants

    @Test func theConstantsArePinned() {
        #expect(ReplyWire.wireVersion == 1)
        #expect(ReplyWire.zoneName == "napcat-approvals-v1")
        #expect(ReplyWire.zoneName == ApprovalWire.zoneName, "the approvals' zone")
        #expect(ReplyWire.slotByteCount == 16, "128-bit slots")
        #expect(ReplyWire.slotHexDigits == 2 * ReplyWire.slotByteCount)
        #expect(ReplyWire.replyNameSuffix == "-reply")
        #expect(ReplyWire.statusNameSuffix == "-status")
        #expect(ReplyWire.remoteStopName == "remote-stop")
        #expect(ReplyWire.offerSubscriptionID == "napcat-offer-created-v1")
        #expect(ReplyWire.offerSubscriptionID != ApprovalWire.promptSubscriptionID, "its own subscription")
        #expect(ReplyWire.offerSubscriptionID != AlertWire.subscriptionID, "its own subscription")
    }

    // MARK: The offer's lifetime

    /// The ceiling is one hour, the cap ten minutes and the shortest life
    /// five minutes; the cap is never above the ceiling.
    @Test func theLifetimeConstantsArePinned() {
        let ceiling: Int = ReplyWire.maxOfferLifetimeSeconds
        let cap: Int = ReplyWire.offerLifetimeCapSeconds
        let shortest: Int = ReplyWire.minOfferLifetimeSeconds
        #expect(ceiling == 3_600, "one hour")
        #expect(cap == 600, "ten minutes")
        #expect(shortest == 300, "five minutes")
        #expect(cap <= ceiling, "the cap is never above the ceiling")
        #expect(shortest <= cap, "the shortest life fits under the cap")
    }

    struct LifetimeRow: Sendable, CustomTestStringConvertible {
        let minted: Int
        let expires: Int
        let valid: Bool
        let note: String
        var testDescription: String { note }
    }

    /// The phone accepts an offer only when 0 < expires - minted <= the cap
    /// (600 s), both times being whole seconds that are not negative.
    static let lifetimes: [LifetimeRow] = [
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_600, valid: true, note: "600 s, the cap"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_599, valid: true, note: "599 s"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_300, valid: true, note: "300 s"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_001, valid: true, note: "1 s"),
        LifetimeRow(minted: 0, expires: 600, valid: true, note: "minted at 0"),
        LifetimeRow(minted: Int.max - 600, expires: Int.max, valid: true, note: "600 s at the largest time"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_601, valid: false, note: "601 s, one past the cap"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_003_600, valid: false, note: "3,600 s, the ceiling"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_800_000_000, valid: false, note: "0 s"),
        LifetimeRow(minted: 1_800_000_000, expires: 1_799_999_999, valid: false, note: "a negative life"),
        LifetimeRow(minted: 1_800_000_600, expires: 1_800_000_000, valid: false, note: "the times swapped"),
        LifetimeRow(minted: -1, expires: 599, valid: false, note: "a negative mint"),
        LifetimeRow(minted: -600, expires: 0, valid: false, note: "a negative mint, 600 s"),
        LifetimeRow(minted: Int.min, expires: 0, valid: false, note: "the smallest mint"),
        LifetimeRow(minted: 0, expires: Int.max, valid: false, note: "the largest life"),
        LifetimeRow(minted: Int.max, expires: Int.min, valid: false, note: "the largest mint, the smallest end"),
    ]

    @Test(arguments: ReplyWireContractTests.lifetimes)
    func theOfferLifetimeIsHeldToTheCap(_ row: LifetimeRow) {
        #expect(ReplyWire.isOfferLifetimeValid(minted: row.minted, expires: row.expires) == row.valid)
    }

    // MARK: Records

    /// The four record types, and nothing else; none is an approvals type.
    @Test func theRecordTypesArePinned() {
        let types: [String] = ReplyWire.RecordType.allCases.map(\.rawValue)
        #expect(types == ["ReplyOffer", "Reply", "ReplyStatus", "RemoteStop"])
        let approvals: [String] = ApprovalWire.RecordType.allCases.map(\.rawValue) + [AlertWire.recordType]
        #expect(!types.contains { type in approvals.contains { $0.utf8.elementsEqual(type.utf8) } })
    }

    /// The field sets are exact, and every field a person could read, and
    /// every key-bound value, is encrypted; the version, the kinds and the
    /// times are not.
    @Test func theFieldSetsArePinned() {
        #expect(ReplyWire.OfferField.allCases.map(\.rawValue)
            == ["wireVersion", "kind", "minted", "expires", "pairing", "label", "context", "contextState", "signature"])
        #expect(ReplyWire.ReplyField.allCases.map(\.rawValue) == ["wireVersion", "decided", "kind", "text", "signature"])
        #expect(ReplyWire.StatusField.allCases.map(\.rawValue) == ["wireVersion", "time", "pairing", "code", "reply", "signature"])
        #expect(ReplyWire.encryptedOfferFields == [.pairing, .label, .context, .contextState, .signature])
        #expect(ReplyWire.encryptedReplyFields == [.kind, .text, .signature])
        #expect(ReplyWire.encryptedStatusFields == [.pairing, .code, .reply, .signature])
        let clearOffer: [ReplyWire.OfferField] = ReplyWire.OfferField.allCases.filter { !ReplyWire.encryptedOfferFields.contains($0) }
        let clearReply: [ReplyWire.ReplyField] = ReplyWire.ReplyField.allCases.filter { !ReplyWire.encryptedReplyFields.contains($0) }
        let clearStatus: [ReplyWire.StatusField] = ReplyWire.StatusField.allCases.filter { !ReplyWire.encryptedStatusFields.contains($0) }
        #expect(clearOffer == [.wireVersion, .kind, .minted, .expires])
        #expect(clearReply == [.wireVersion, .decided])
        #expect(clearStatus == [.wireVersion, .time])
        let names: [String] = ReplyWire.OfferField.allCases.map(\.rawValue) + ReplyWire.ReplyField.allCases.map(\.rawValue)
            + ReplyWire.StatusField.allCases.map(\.rawValue)
        for leak in ["session", "request", "topic", "cwd", "path", "nonce", "fingerprint"] {
            #expect(!names.contains { $0.lowercased().contains(leak) }, "a reply field names '\(leak)'")
        }
    }

    // MARK: Tokens

    @Test func theTokensArePinned() {
        #expect(ReplyWire.OfferKind.allCases.map(\.token) == ["idle"])
        #expect(ReplyWire.ReplyKind.allCases.map(\.token) == ["text"])
        #expect(ReplyWire.ContextState.allCases.map(\.token) == ["shown", "cut", "suppressed"])
        #expect(ReplyWire.StatusCode.allCases.map(\.token)
            == ["delivered", "unconfirmed", "notDelivered", "answeredAtMac", "expired", "refused", "withdrawn"])
    }

    /// Each token reads back as itself.
    @Test func everyTokenReadsBackAsItself() {
        for kind in ReplyWire.OfferKind.allCases { #expect(ReplyWire.OfferKind.read(kind.token) == kind) }
        for kind in ReplyWire.ReplyKind.allCases { #expect(ReplyWire.ReplyKind.read(kind.token) == kind) }
        for state in ReplyWire.ContextState.allCases { #expect(ReplyWire.ContextState.read(state.token) == state) }
        for code in ReplyWire.StatusCode.allCases { #expect(ReplyWire.StatusCode.read(code.token) == code) }
    }

    /// Spellings near a token that are not it.
    static func near(_ token: String) -> [String] {
        let first = String(token.prefix(1))
        return ["", " ", token + " ", " " + token, token + "\n", token + "\r\n", "\t" + token, token + "\u{0000}",
                token.uppercased(), first.uppercased() + String(token.dropFirst()), token.lowercased() == token ? token + "s" : token.lowercased(),
                String(token.dropLast()), token + token, token + "\u{0301}", token + "\u{200B}", "\u{FEFF}" + token,
                "\"" + token + "\"", token.replacingOccurrences(of: "e", with: "\u{0435}")]
    }

    /// Unknown kinds, states and codes are refused, and so is every other
    /// table's token.
    @Test func unknownTokensAreRefused() {
        var refused = 0
        for kind in ReplyWire.OfferKind.allCases {
            for other in Self.near(kind.token) where other != kind.token {
                #expect(ReplyWire.OfferKind.read(other) == nil, "offer kind \(other.debugDescription)")
                refused += 1
            }
        }
        for kind in ReplyWire.ReplyKind.allCases {
            for other in Self.near(kind.token) where other != kind.token {
                #expect(ReplyWire.ReplyKind.read(other) == nil, "reply kind \(other.debugDescription)")
                refused += 1
            }
        }
        for state in ReplyWire.ContextState.allCases {
            for other in Self.near(state.token) where other != state.token {
                #expect(ReplyWire.ContextState.read(other) == nil, "context state \(other.debugDescription)")
                refused += 1
            }
        }
        for code in ReplyWire.StatusCode.allCases {
            for other in Self.near(code.token) where other != code.token {
                #expect(ReplyWire.StatusCode.read(other) == nil, "status code \(other.debugDescription)")
                refused += 1
            }
        }
        #expect(refused >= 150, "vacuity: \(refused) near spellings refused")
        // No table reads another's tokens.
        for token in ["text", "idle", "shown", "delivered", "ok", "allow", "deny", "answered", "notdelivered", "answeredatmac",
                      "not_delivered", "Delivered", "DELIVERED"] {
            #expect(ReplyWire.OfferKind.read(token) == (token == "idle" ? .idle : nil), "\(token)")
            #expect(ReplyWire.ReplyKind.read(token) == (token == "text" ? .text : nil), "\(token)")
        }
        for token in ["ok", "allow", "deny", "answered", "notdelivered", "answeredatmac", "not_delivered", "Delivered", "DELIVERED",
                      "idle", "text", "shown", "cut"] {
            #expect(ReplyWire.StatusCode.read(token) == nil, "\(token)")
        }
        for token in ["delivered", "idle", "text", "Shown", "CUT", "suppress", "hidden", "masked"] {
            #expect(ReplyWire.ContextState.read(token) == nil, "\(token)")
        }
    }

    /// The reply digest a status carries: 32 bytes exactly when the offer
    /// had taken a verified reply, and no bytes when it had not. By code:
    /// `delivered`, `unconfirmed` and `notDelivered` must carry it;
    /// `refused` must not; the other three may. Ten of the fourteen pairs
    /// of code and length are allowed.
    @Test func theStatusCarriesTheReplyDigestAsItsCodeAllows() {
        let must: [ReplyWire.StatusCode] = [.delivered, .unconfirmed, .notDelivered]
        let never: [ReplyWire.StatusCode] = [.refused]
        let either: [ReplyWire.StatusCode] = [.answeredAtMac, .expired, .withdrawn]
        #expect(must.count + never.count + either.count == ReplyWire.StatusCode.allCases.count, "every code is in one list")
        var allowed = 0, refused = 0
        for code in ReplyWire.StatusCode.allCases {
            for length in [0, 32] {
                let expected: Bool = length == 32 ? !never.contains(code) : !must.contains(code)
                #expect(code.allowsReply(byteCount: length) == expected, "\(code.token), \(length) bytes")
                if code.allowsReply(byteCount: length) { allowed += 1 } else { refused += 1 }
            }
            for length in [1, 31, 33, 64, -1] {
                #expect(!code.allowsReply(byteCount: length), "\(code.token), \(length) bytes")
            }
        }
        #expect(allowed == 10 && refused == 4, "ten pairs allowed, four refused")
    }

    // MARK: Record names

    struct NameRow: Sendable, CustomTestStringConvertible {
        let slot: String
        let offer: String
        var testDescription: String { offer }
    }

    static let nameRows: [NameRow] = [
        NameRow(slot: "0123456789abcdeffedcba9876543210", offer: "0123456789abcdeffedcba9876543210"),
        NameRow(slot: "00000000000000000000000000000001", offer: "00000000000000000000000000000001"),
        NameRow(slot: "10000000000000000000000000000000", offer: "10000000000000000000000000000000"),
        NameRow(slot: "ffffffffffffffffffffffffffffffff", offer: "ffffffffffffffffffffffffffffffff"),
    ]

    /// The suite's own hex reading (never the wire's).
    static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex.utf8)
        return stride(from: 0, to: digits.count - 1, by: 2).map {
            UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) ?? 0
        }
    }

    /// An offer is named by its slot, its reply and its status by that name
    /// and `-reply` or `-status`; each name reads back as what it names.
    @Test(arguments: ReplyWireContractTests.nameRows)
    func theRecordNamesArePinned(_ row: NameRow) {
        let slot: [UInt8] = Self.bytes(row.slot)
        #expect(slot.count == 16)
        #expect(ReplyWire.name(of: .offer(slot: slot)) == row.offer)
        #expect(ReplyWire.name(of: .reply(slot: slot)) == row.offer + "-reply")
        #expect(ReplyWire.name(of: .status(slot: slot)) == row.offer + "-status")
        #expect(ReplyWire.readName(row.offer) == .offer(slot: slot))
        #expect(ReplyWire.readName(row.offer + "-reply") == .reply(slot: slot))
        #expect(ReplyWire.readName(row.offer + "-status") == .status(slot: slot))
    }

    @Test func theStopRecordHasOneName() {
        #expect(ReplyWire.name(of: .remoteStop) == "remote-stop")
        #expect(ReplyWire.readName("remote-stop") == .remoteStop)
    }

    /// A name is only made for a slot: 16 bytes, not all zero.
    @Test func aNameIsMadeForASlotOnly() {
        for slot: [UInt8] in [[], [UInt8](repeating: 1, count: 15), [UInt8](repeating: 1, count: 17), [UInt8](repeating: 0, count: 16),
                              [UInt8](repeating: 1, count: 32)] {
            #expect(ReplyWire.name(of: .offer(slot: slot)) == nil, "\(slot.count) bytes")
            #expect(ReplyWire.name(of: .reply(slot: slot)) == nil, "\(slot.count) bytes")
            #expect(ReplyWire.name(of: .status(slot: slot)) == nil, "\(slot.count) bytes")
            #expect(!ReplyWire.isSlot(slot), "\(slot.count) bytes")
        }
        #expect(ReplyWire.isSlot([UInt8](repeating: 0, count: 15) + [1]), "the lowest slot that is not zero")
    }

    /// Names are read strictly: nothing but the four forms is a reply
    /// record's name.
    @Test func recordNamesAreReadStrictly() {
        let slot = "0123456789abcdeffedcba9876543210"
        let refused: [String] = [
            "", "-reply", "-status", "remote", "stop",
            "0123456789ABCDEFFEDCBA9876543210", "0123456789abcdeffedcba987654321", "0123456789abcdeffedcba98765432100",
            "00000000000000000000000000000000", "00000000000000000000000000000000-reply", "00000000000000000000000000000000-status",
            "0123456789abcdefgedcba9876543210", "0123456789abcdef fedcba987654321", "0123456789abcdeffedcba987654321-",
            slot + "-Reply", slot + "-REPLY", slot + "-replies", slot + "-repl", slot + "-reply ", slot + " -reply", slot + "-reply\n",
            slot + "-status-reply", slot + "-reply-status", slot + "-reply-reply", slot + "-statuses", slot + "-Status",
            slot + "_reply", slot + "reply", slot + "-", slot + "-decision", slot + "-x", slot + slot, " " + slot, slot + " ",
            slot + "\n", slot + "\u{0000}", "\u{FEFF}" + slot, slot + "\u{0301}",
            "Remote-Stop", "remote-stop ", " remote-stop", "remote-stop\n", "remote_stop", "remotestop", "remote-stop-reply",
            "remote-stops", "Remote-stop", "REMOTE-STOP", "remote\u{2010}stop",
            "\u{FF10}123456789abcdeffedcba9876543210",
        ]
        for name in refused {
            #expect(ReplyWire.readName(name) == nil, "\(name.debugDescription) must be refused")
        }
        #expect(refused.count == 50, "vacuity: every refusal row runs")
        #expect(ReplyWire.readName(slot) != nil, "vacuity: the slot alone is a name")
    }

    /// An approval prompt's decision record is never read as a reply record.
    @Test func aDecisionNameIsNeverAReplyName() throws {
        let id: PromptID = try #require(PromptID(high: 0x0123_4567_89ab_cdef, low: 0xfedc_ba98_7654_3210))
        #expect(ReplyWire.readName(ApprovalWire.decisionRecordName(for: id)) == nil)
        #expect(ReplyWire.readName(id.hex) == .offer(slot: Self.bytes(id.hex)), "the one shared form: 32 hex digits")
    }

    // MARK: Record shapes

    /// What a field holds in its CloudKit record: an Int, a token (a String
    /// read byte for byte by the wire's own `read`), a Date (whole seconds
    /// from 0 to 2^53; a fraction or a value outside is refused), or bytes.
    enum ValueKind: Sendable {
        case int
        case token
        case date
        case bytes
    }

    /// One field of one record type: what it holds; for bytes, how many a
    /// present value holds (`least` to `most`) and whether its empty value
    /// is spelled by leaving the field out (`absentIsEmpty`: a writer never
    /// stores an empty value, and a reader takes an absent one as empty and
    /// refuses a present empty one); and whether it is stored encrypted.
    /// Every field that is not `absentIsEmpty` is required.
    struct ShapeRow: Sendable, CustomTestStringConvertible {
        let record: ReplyWire.RecordType
        let field: String
        let kind: ValueKind
        let least: Int
        let most: Int
        let absentIsEmpty: Bool
        let encrypted: Bool
        var testDescription: String { record.rawValue + "." + field }

        init(_ record: ReplyWire.RecordType, _ field: String, _ kind: ValueKind, least: Int = 0, most: Int = 0, absentIsEmpty: Bool = false,
             encrypted: Bool) {
            self.record = record
            self.field = field
            self.kind = kind
            self.least = least
            self.most = most
            self.absentIsEmpty = absentIsEmpty
            self.encrypted = encrypted
        }
    }

    /// The record shapes, frozen for both devices: each field of each
    /// record type once. The stop record has no field.
    static let recordShapes: [ShapeRow] = [
        ShapeRow(.offer, "wireVersion", .int, encrypted: false),
        ShapeRow(.offer, "kind", .token, encrypted: false),
        ShapeRow(.offer, "minted", .date, encrypted: false),
        ShapeRow(.offer, "expires", .date, encrypted: false),
        ShapeRow(.offer, "pairing", .bytes, least: 32, most: 32, encrypted: true),
        ShapeRow(.offer, "label", .bytes, least: 1, most: 64, absentIsEmpty: true, encrypted: true),
        ShapeRow(.offer, "context", .bytes, least: 1, most: 4_096, absentIsEmpty: true, encrypted: true),
        ShapeRow(.offer, "contextState", .token, encrypted: true),
        ShapeRow(.offer, "signature", .bytes, least: 64, most: 64, encrypted: true),
        ShapeRow(.reply, "wireVersion", .int, encrypted: false),
        ShapeRow(.reply, "decided", .date, encrypted: false),
        ShapeRow(.reply, "kind", .token, encrypted: true),
        ShapeRow(.reply, "text", .bytes, least: 1, most: 8_192, encrypted: true),
        ShapeRow(.reply, "signature", .bytes, least: 64, most: 64, encrypted: true),
        ShapeRow(.status, "wireVersion", .int, encrypted: false),
        ShapeRow(.status, "time", .date, encrypted: false),
        ShapeRow(.status, "pairing", .bytes, least: 32, most: 32, encrypted: true),
        ShapeRow(.status, "code", .token, encrypted: true),
        ShapeRow(.status, "reply", .bytes, least: 32, most: 32, absentIsEmpty: true, encrypted: true),
        ShapeRow(.status, "signature", .bytes, least: 64, most: 64, encrypted: true),
    ]

    /// The rows of one record type, in order.
    static func shapes(of record: ReplyWire.RecordType) -> [ShapeRow] {
        recordShapes.filter { $0.record == record }
    }

    /// The table covers each field of the wire's tables once, in the wire's
    /// order, and marks encrypted exactly the fields the wire encrypts; the
    /// stop record has no row.
    @Test func theRecordShapesFollowTheWire() {
        let fields: [(ReplyWire.RecordType, [String], [String])] = [
            (.offer, ReplyWire.OfferField.allCases.map(\.rawValue), ReplyWire.encryptedOfferFields.map(\.rawValue)),
            (.reply, ReplyWire.ReplyField.allCases.map(\.rawValue), ReplyWire.encryptedReplyFields.map(\.rawValue)),
            (.status, ReplyWire.StatusField.allCases.map(\.rawValue), ReplyWire.encryptedStatusFields.map(\.rawValue)),
            (.remoteStop, [], []),
        ]
        #expect(fields.map { $0.0 } == ReplyWire.RecordType.allCases, "every record type")
        for (record, wire, encrypted) in fields {
            let rows: [ShapeRow] = Self.shapes(of: record)
            #expect(rows.map(\.field) == wire, "\(record.rawValue): each field once, in the wire's order")
            #expect(rows.filter(\.encrypted).map(\.field) == encrypted, "\(record.rawValue): encrypted as the wire says")
        }
        #expect(Self.recordShapes.count == 20, "vacuity: every row is compared")
    }

    /// The kinds and bounds: the version an Int, the times Dates, the kinds,
    /// the context's state and the code tokens; every key-bound value its
    /// exact length; the label, the context and the reply's text within the
    /// wire's own caps; and only the label, the context and the status's
    /// reply digest spelled empty by their absence.
    @Test func theRecordShapesArePinned() {
        let kinds: [String: ValueKind] = ["wireVersion": .int, "minted": .date, "expires": .date, "decided": .date, "time": .date,
                                          "kind": .token, "contextState": .token, "code": .token]
        for row in Self.recordShapes {
            if let kind = kinds[row.field] {
                #expect(row.kind == kind, "\(row.testDescription)")
            } else {
                #expect(row.kind == .bytes, "\(row.testDescription)")
            }
            if row.kind != .bytes {
                #expect(row.least == 0 && row.most == 0 && !row.absentIsEmpty, "\(row.testDescription): no byte bound")
            } else {
                #expect(row.least >= 1 && row.least <= row.most, "\(row.testDescription): a present value holds a byte")
            }
        }
        let bounds: [String: (Int, Int)] = [
            "ReplyOffer.pairing": (ApprovalSigning.digestByteCount, ApprovalSigning.digestByteCount),
            "ReplyOffer.label": (1, ApprovalProjectLabel.maxByteCount),
            "ReplyOffer.context": (1, ReplyTextPolicy.maxShownContextByteCount),
            "ReplyOffer.signature": (ApprovalSigning.signatureByteCount, ApprovalSigning.signatureByteCount),
            "Reply.text": (1, ReplyTextPolicy.maxByteCount),
            "Reply.signature": (ApprovalSigning.signatureByteCount, ApprovalSigning.signatureByteCount),
            "ReplyStatus.pairing": (ApprovalSigning.digestByteCount, ApprovalSigning.digestByteCount),
            "ReplyStatus.reply": (ApprovalSigning.digestByteCount, ApprovalSigning.digestByteCount),
            "ReplyStatus.signature": (ApprovalSigning.signatureByteCount, ApprovalSigning.signatureByteCount),
        ]
        let byteRows: [ShapeRow] = Self.recordShapes.filter { $0.kind == .bytes }
        #expect(byteRows.map(\.testDescription).sorted() == bounds.keys.sorted(), "every bytes field has its bound")
        for row in byteRows {
            let bound: (Int, Int) = bounds[row.testDescription] ?? (-1, -1)
            let least: Bool = bound.0 == row.least
            let most: Bool = bound.1 == row.most
            #expect(least && most, "\(row.testDescription)")
        }
        let absent: [String] = Self.recordShapes.filter(\.absentIsEmpty).map(\.testDescription)
        #expect(absent == ["ReplyOffer.label", "ReplyOffer.context", "ReplyStatus.reply"])
    }
}
// MARK: - END REPLY WIRE CONTRACT

/// The phone runs the very same suite: the region between the markers is
/// byte-identical in both files (like the signing vectors' twins), so a row
/// changed on one device alone fails here.
struct ReplyWireContractTwinTests {
    static let macFile = "Tests/NapCatTests/ReplyWireContractTests.swift"
    static let phoneFile = "ios/NapCatPhone/NapCatPhoneTests/ReplyWireContractTests.swift"
    static let opening = "\n// MARK: - BEGIN REPLY WIRE CONTRACT\n"
    static let closing = "\n// MARK: - END REPLY WIRE CONTRACT\n"

    /// The one region from the opening marker line through the closing one,
    /// or nil when either marker is missing or doubled.
    static func region(_ text: String) -> String? {
        guard ApprovalChannelStructureTests.count(opening, in: text) == 1, ApprovalChannelStructureTests.count(closing, in: text) == 1,
              let start = text.range(of: opening), let end = text.range(of: closing, range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.lowerBound..<end.upperBound])
    }

    static func file(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    @Test func thePhoneRunsTheSameContract() throws {
        let mac = try #require(Self.region(try Self.file(Self.macFile)))
        let phone = try #require(Self.region(try Self.file(Self.phoneFile)))
        let whole: Bool = mac.contains("@Suite struct ReplyWireContractTests {") && mac.contains("static let lifetimes: [LifetimeRow] = [")
            && mac.contains("func aDecisionNameIsNeverAReplyName()")
        #expect(whole && mac.count > 10_000, "vacuity: the whole suite is compared (\(mac.count))")
        #expect(mac == phone, "the phone's reply wire contract drifted from the Mac's — keep the twins alike")
        // The comparison bites: one changed value, a dropped row, a second
        // region, a missing end.
        let value = mac.replacingOccurrences(of: "expires: 1_800_000_601, valid: false", with: "expires: 1_800_000_601, valid: true")
        #expect(value != mac && value != phone)
        let dropped = mac.replacingOccurrences(of: "            slot + \"_reply\", ", with: "            ")
        #expect(dropped != mac && dropped != phone)
        #expect(Self.region("x" + Self.opening + "a" + Self.closing + Self.opening + "b" + Self.closing) == nil)
        #expect(Self.region("x" + Self.opening + "a") == nil)
    }
}

/// The ceiling and the cap are constants of their own (Mac only: it reads
/// the source): each is written as its own number in `ReplyWire.swift`,
/// which names nothing of the prompt window, so a change to the prompt
/// window moves neither.
struct ReplyWireLifetimeSourceTests {
    static let definitions: [String] = ["public static let maxOfferLifetimeSeconds = 3_600",
                                        "public static let offerLifetimeCapSeconds = 600",
                                        "public static let minOfferLifetimeSeconds = 300"]
    static let promptWindow: [String] = ["PromptTimeToLive", "promptTimeToLive", "ApprovalWire.max", "ApprovalWire.min"]

    static func failures(_ code: String) -> [String] {
        var failures: [String] = Self.definitions.filter { definition in
            code.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces) == definition }.count != 1
        }.map { "not written as its own number: \($0)" }
        failures += Self.promptWindow.filter { code.contains($0) }.map { "names the prompt window: \($0)" }
        return failures
    }

    @Test func theCeilingAndTheCapAreTheirOwnNumbers() throws {
        let code: String = try WireContractTests.wireCode("ReplyWire.swift")
        #expect(Self.failures(code).isEmpty, "\(Self.failures(code))")
        // The lock can fail: each value taken from the prompt window, or
        // written another way, is seen.
        let changed: [(String, String)] = [
            ("public static let maxOfferLifetimeSeconds = 3_600", "public static let maxOfferLifetimeSeconds = ApprovalWire.maxPromptTimeToLiveSeconds"),
            ("public static let offerLifetimeCapSeconds = 600", "public static let offerLifetimeCapSeconds = ApprovalWire.promptTimeToLiveSeconds"),
            ("public static let minOfferLifetimeSeconds = 300", "public static let minOfferLifetimeSeconds = ApprovalWire.minPromptTimeToLiveSeconds"),
            ("public static let maxOfferLifetimeSeconds = 3_600", "public static let maxOfferLifetimeSeconds = 3_600 * 1"),
            ("public static let offerLifetimeCapSeconds = 600", "public static let offerLifetimeCapSeconds = 600 // ten minutes"),
        ]
        for (from, to) in changed {
            let mutant: String = code.replacingOccurrences(of: from, with: to)
            #expect(mutant != code, "canary '\(to)' did not apply")
            #expect(!Self.failures(mutant).isEmpty, "canary '\(to)' must fail the lock")
        }
        let extra: String = code + "\nlet zz = ApprovalWire.maxPromptTimeToLiveSeconds\n"
        #expect(!Self.failures(extra).isEmpty, "a reference anywhere in the file is seen")
    }
}
