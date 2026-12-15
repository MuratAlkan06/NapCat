// NapCatWire — F4 replies: the record contract of the reply wire, the
// offer's lifetime and its closed tokens (issue #357). Design:
// design/remote-approvals.md, "Replies: the wire core".
//
// A reply is text the owner types on the paired iPhone for one Claude Code
// session that is idle. The Mac offers it (a record the Mac signs), the
// phone answers once (a record the phone signs) and the Mac reports what
// became of the offer, once (a record the Mac signs). The stop record is
// presence only. Since issue #368 the phone reads offers and statuses live
// while its own Replies switch is on, and writes its replies and the stop
// record live.
//
// PURE — no imports, no I/O, no clock, no randomness: constants, strict
// readers and one rule. Every token (a kind, a context state, a status
// code) and every record name is read byte for byte against its one
// spelling: nothing is compared by its characters, looked up by a hashed
// key or normalised. Anything outside its table is refused (nil), never
// repaired. `ReplyWireContractTests` pins every value on both devices.

/// The CloudKit contract of the reply records, their names and the tokens
/// they carry, shared by the Mac and the phone.
///
/// The records live in the approvals' zone of the private database. An
/// offer is named by its slot, 128 random bits the Mac mints, as 32
/// lowercase hex digits; its reply and its status by that name and
/// `-reply` or `-status`. No record name carries anything about the
/// session.
public enum ReplyWire {
    /// The version every reply record carries in its `wireVersion` field
    /// and every reply message signs in its `wire` field: a constant of its
    /// own. A reader ignores any record with another value.
    public static let wireVersion = 1

    /// The zone the reply records live in: the approvals' zone (spelled
    /// once, in ApprovalWire).
    public static let zoneName = ApprovalWire.zoneName

    /// The phone's ONE query subscription for new offers
    /// (firesOnRecordCreation in `zoneName`). Distinct from the alert and
    /// prompt subscriptions, so none of them buzzes for another's records.
    public static let offerSubscriptionID = "napcat-offer-created-v1"

    // MARK: - The offer's lifetime

    /// The longest life an offer can ever be given: one hour, in seconds.
    /// A constant of its own, never taken from the prompt window.
    public static let maxOfferLifetimeSeconds = 3_600

    /// The life an offer is held to: ten minutes, in seconds. Never above
    /// `maxOfferLifetimeSeconds`. The phone refuses an offer that signs a
    /// longer one, so raising it is one reviewed change to both builds.
    public static let offerLifetimeCapSeconds = 600

    /// The shortest life the Mac gives an offer: five minutes, in seconds.
    public static let minOfferLifetimeSeconds = 300

    /// Whether an offer's two signed times give it a life the phone
    /// accepts: more than none, and no more than `offerLifetimeCapSeconds`.
    /// Both are whole seconds on the Mac's clock; a negative one is refused,
    /// so the difference cannot overflow.
    public static func isOfferLifetimeValid(minted: Int, expires: Int) -> Bool {
        guard minted >= 0, expires >= 0 else { return false }
        let life = expires - minted
        return life > 0 && life <= offerLifetimeCapSeconds
    }

    // MARK: - Records

    /// The four record types, and nothing else.
    public enum RecordType: String, CaseIterable, Sendable {
        /// Mac → phone: one offer to answer one idle session, signed by the
        /// Mac's per-pairing key.
        case offer = "ReplyOffer"
        /// Phone → Mac: the owner's one reply to one offer, signed by the
        /// paired phone's key.
        case reply = "Reply"
        /// Mac → phone: what became of one offer, once, signed by the Mac.
        case status = "ReplyStatus"
        /// Phone → Mac: stop remote control. Presence only: no field is
        /// read.
        case remoteStop = "RemoteStop"
    }

    /// An offer record's fields — the complete set. The slot is the record's
    /// name; the digest the offer signs as `shown` is taken over `label`,
    /// `context` and `contextState`.
    public enum OfferField: String, CaseIterable, Sendable {
        /// `wireVersion` (Int).
        case wireVersion
        /// One of `OfferKind`.
        case kind
        /// When the Mac minted the offer: unix seconds on the Mac's clock.
        case minted
        /// When the offer ends: unix seconds on the Mac's clock.
        case expires
        /// The pairing digest of both keys: 32 bytes.
        case pairing
        /// The session's project label, as bytes.
        case label
        /// The end of Claude's last message, as bytes.
        case context
        /// One of `ContextState`.
        case contextState
        /// The Mac's signature over `ReplySigning.offerMessage`: 64 bytes.
        case signature
    }

    /// The offer fields stored as CloudKit encrypted values: everything
    /// but the version, the kind and the two times.
    public static let encryptedOfferFields: [OfferField] = [.pairing, .label, .context, .contextState, .signature]

    /// A reply record's fields — the complete set. The slot is in the
    /// record's name.
    public enum ReplyField: String, CaseIterable, Sendable {
        /// `wireVersion` (Int).
        case wireVersion
        /// When the owner sent it: unix seconds on the phone's clock.
        case decided
        /// One of `ReplyKind`.
        case kind
        /// The reply's exact bytes, never normalised.
        case text
        /// The paired phone's signature over `ReplySigning.replyMessage`:
        /// 64 bytes.
        case signature
    }

    /// The reply fields stored as CloudKit encrypted values: everything but
    /// the version and the time.
    public static let encryptedReplyFields: [ReplyField] = [.kind, .text, .signature]

    /// A status record's fields — the complete set. The slot is in the
    /// record's name.
    public enum StatusField: String, CaseIterable, Sendable {
        /// `wireVersion` (Int).
        case wireVersion
        /// When the Mac ended the offer: unix seconds on the Mac's clock.
        case time
        /// The pairing digest of both keys: 32 bytes.
        case pairing
        /// One of `StatusCode`.
        case code
        /// The SHA-256 of the reply the offer took (32 bytes), or no bytes.
        case reply
        /// The Mac's signature over `ReplySigning.statusMessage`: 64 bytes.
        case signature
    }

    /// The status fields stored as CloudKit encrypted values: everything
    /// but the version and the time.
    public static let encryptedStatusFields: [StatusField] = [.pairing, .code, .reply, .signature]

    // MARK: - Tokens

    /// An offer's kind, the token its `kind` field and message carry.
    public enum OfferKind: CaseIterable, Sendable {
        /// A main turn ended with an answer and the session is idle.
        case idle

        public var token: String {
            switch self {
            case .idle: "idle"
            }
        }

        /// The kind `token` spells, byte for byte; nil for any other text.
        public static func read(_ token: String) -> OfferKind? {
            allCases.first { $0.token.utf8.elementsEqual(token.utf8) }
        }
    }

    /// A reply's kind, the token its `kind` field and message carry.
    public enum ReplyKind: CaseIterable, Sendable {
        /// Free text.
        case text

        public var token: String {
            switch self {
            case .text: "text"
            }
        }

        /// The kind `token` spells, byte for byte; nil for any other text.
        public static func read(_ token: String) -> ReplyKind? {
            allCases.first { $0.token.utf8.elementsEqual(token.utf8) }
        }
    }

    /// What became of the context an offer shows.
    public enum ContextState: CaseIterable, Sendable {
        /// Shown whole.
        case shown
        /// Shown, cut to its end.
        case cut
        /// Not shown: the context is empty.
        case suppressed

        public var token: String {
            switch self {
            case .shown: "shown"
            case .cut: "cut"
            case .suppressed: "suppressed"
            }
        }

        /// The state `token` spells, byte for byte; nil for any other text.
        public static func read(_ token: String) -> ContextState? {
            allCases.first { $0.token.utf8.elementsEqual(token.utf8) }
        }
    }

    /// What became of an offer: the seven codes a status may carry, and no
    /// other.
    public enum StatusCode: CaseIterable, Sendable {
        /// The session reported that a turn started with the reply's text.
        case delivered
        /// The text was handed on; no start was reported in time.
        case unconfirmed
        /// The reply was not handed on, or the session dropped it.
        case notDelivered
        /// The owner acted at the Mac first.
        case answeredAtMac
        /// The offer's life ended first.
        case expired
        /// Replies that did not verify ended the offer.
        case refused
        /// The session moved on, or the offer was withdrawn.
        case withdrawn

        public var token: String {
            switch self {
            case .delivered: "delivered"
            case .unconfirmed: "unconfirmed"
            case .notDelivered: "notDelivered"
            case .answeredAtMac: "answeredAtMac"
            case .expired: "expired"
            case .refused: "refused"
            case .withdrawn: "withdrawn"
            }
        }

        /// The code `token` spells, byte for byte; nil for any other text.
        public static func read(_ token: String) -> StatusCode? {
            allCases.first { $0.token.utf8.elementsEqual(token.utf8) }
        }

        /// Whether a status with this code may carry a reply digest of
        /// `byteCount` bytes. The digest is 32 bytes exactly when the offer
        /// had taken a verified reply, and no bytes when it had not:
        /// `delivered`, `unconfirmed` and `notDelivered` always carry it,
        /// `refused` never does, and the other three may.
        public func allowsReply(byteCount: Int) -> Bool {
            switch self {
            case .delivered, .unconfirmed, .notDelivered:
                byteCount == ApprovalSigning.digestByteCount
            case .refused:
                byteCount == 0
            case .answeredAtMac, .expired, .withdrawn:
                byteCount == 0 || byteCount == ApprovalSigning.digestByteCount
            }
        }
    }

    // MARK: - Record names

    /// A slot is 128 random bits.
    public static let slotByteCount = 16

    /// ... written as exactly this many lowercase hex digits.
    public static let slotHexDigits = 32

    /// What follows the slot in a reply record's name.
    public static let replyNameSuffix = "-reply"

    /// What follows the slot in a status record's name.
    public static let statusNameSuffix = "-status"

    /// The stop record's one name.
    public static let remoteStopName = "remote-stop"

    /// A reply record's name, as read.
    public enum RecordName: Equatable, Sendable {
        /// An offer, named by its slot.
        case offer(slot: [UInt8])
        /// The reply to the offer of this slot.
        case reply(slot: [UInt8])
        /// The status of the offer of this slot.
        case status(slot: [UInt8])
        /// The stop record.
        case remoteStop
    }

    /// Whether `slot` is a slot: 16 bytes, not all zero (the zero value
    /// marks an unset one, never a random one).
    public static func isSlot(_ slot: [UInt8]) -> Bool {
        slot.count == slotByteCount && slot.contains { $0 != 0 }
    }

    /// The record's name: the slot as 32 lowercase hex digits, then nothing
    /// (an offer), `-reply` or `-status`; the stop record's is `remote-stop`.
    /// nil for a slot that is not 16 bytes or is all zero.
    public static func name(of record: RecordName) -> String? {
        switch record {
        case .offer(let slot): isSlot(slot) ? ApprovalSigning.lowercaseHex(slot) : nil
        case .reply(let slot): isSlot(slot) ? ApprovalSigning.lowercaseHex(slot) + replyNameSuffix : nil
        case .status(let slot): isSlot(slot) ? ApprovalSigning.lowercaseHex(slot) + statusNameSuffix : nil
        case .remoteStop: remoteStopName
        }
    }

    /// A record's name read strictly: exactly `remote-stop`, or exactly 32
    /// lowercase hex digits of a slot that is not zero, followed by nothing,
    /// by `-reply` or by `-status`. Anything else (another case, another
    /// length, another ending, a space or a line break anywhere) is nil.
    public static func readName(_ name: String) -> RecordName? {
        let bytes = Array(name.utf8)
        if bytes.elementsEqual(remoteStopName.utf8) { return .remoteStop }
        guard bytes.count >= slotHexDigits, let slot = slot(hex: bytes[0..<slotHexDigits]) else { return nil }
        let ending = bytes[slotHexDigits...]
        if ending.isEmpty { return .offer(slot: slot) }
        if ending.elementsEqual(replyNameSuffix.utf8) { return .reply(slot: slot) }
        if ending.elementsEqual(statusNameSuffix.utf8) { return .status(slot: slot) }
        return nil
    }

    /// The slot 32 lowercase hex digits spell, or nil for any other digit
    /// or a zero slot.
    static func slot(hex digits: ArraySlice<UInt8>) -> [UInt8]? {
        guard digits.count == slotHexDigits else { return nil }
        var slot: [UInt8] = []
        var index = digits.startIndex
        while index < digits.endIndex {
            guard let high = ApprovalSigning.hexDigits.firstIndex(of: digits[index]),
                  let low = ApprovalSigning.hexDigits.firstIndex(of: digits[index + 1]) else { return nil }
            slot.append(UInt8(high << 4 | low))
            index += 2
        }
        return isSlot(slot) ? slot : nil
    }
}
