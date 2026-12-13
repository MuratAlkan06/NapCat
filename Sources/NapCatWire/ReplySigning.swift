// NapCatWire — F4 replies: the CANONICAL BYTES of the reply messages (issue
// #357). Design: design/remote-approvals.md, "Replies: the wire core".
//
// Four messages, each under its own domain: the offer (signed by the Mac's
// per-pairing key), the offer as shown (hashed: its digest is the offer's
// `shown`), the reply (signed by the paired phone's key) and the status
// (signed by the Mac). No domain begins another, or any earlier one. Each
// message is length-prefixed over v1's canonical core (`ApprovalSigning`),
// its fields in one fixed order, and every signed one names the wire
// version, the pairing (the pairing v2 digest of both keys) and the slot.
//
// PURE — no imports, no I/O, no clock, no randomness: byte assembly only.
// The hashing and the ECDSA signing and checking stay in the apps
// (CryptoKit), as for the decision and pairing messages. A reply's text is
// never in a message: its SHA-256 is, which each app takes over the exact
// bytes, never a normalised form. `ReplySigningVectorTests` pins the bytes
// built here and the digests and signatures the apps take of them, row for
// row, on both devices.
//
// A builder REFUSES (nil) any value outside its form: nothing is escaped or
// repaired.

/// The reply formats, shared byte for byte by the phone and the Mac.
public enum ReplySigning {
    // MARK: - Domains (frozen)

    /// The first line of an offer message (signed by the Mac).
    public static let offerDomain = "napcat-offer-v1"
    /// The first line of the input of an offer's `shown` digest: what the
    /// phone shows of the offer.
    public static let offerShownDomain = "napcat-offer-shown-v1"
    /// The first line of a reply message (signed by the paired phone).
    public static let replyDomain = "napcat-reply-v1"
    /// The first line of a status message (signed by the Mac).
    public static let statusDomain = "napcat-status-v1"

    /// The domains of the messages built here.
    public static let domains = [offerDomain, offerShownDomain, replyDomain, statusDomain]

    // MARK: - The offer

    /// The message the Mac signs for one offer: the domain line, then
    /// `wire`, `pairing`, `slot`, `kind`, `minted`, `expires` and `shown`,
    /// each as `<name>:<byte count>\n<bytes>\n`. The version and the times
    /// are base-10 digits with no sign and no leading zero. nil for a
    /// negative version, a pairing or a shown digest that is not 32 bytes,
    /// a slot that is not one (`ReplyWire.isSlot`), or times that give the
    /// offer no life the phone accepts (`ReplyWire.isOfferLifetimeValid`).
    public static func offerMessage(wireVersion: Int, pairing: [UInt8], slot: [UInt8], kind: ReplyWire.OfferKind, minted: Int,
                                    expires: Int, shown: [UInt8]) -> [UInt8]? {
        guard wireVersion >= 0, isDigest(pairing), ReplyWire.isSlot(slot),
              ReplyWire.isOfferLifetimeValid(minted: minted, expires: expires), isDigest(shown) else { return nil }
        return ApprovalSigning.lengthPrefixed(offerDomain, [("wire", decimal(wireVersion)), ("pairing", pairing), ("slot", slot),
                                                            ("kind", Array(kind.token.utf8)), ("minted", decimal(minted)),
                                                            ("expires", decimal(expires)), ("shown", shown)])
    }

    /// What an offer's `shown` digest is taken over: the domain line, then
    /// `label`, `context` and `contextState`, length-prefixed. The label and
    /// the context are the exact bytes the offer record carries, any bytes
    /// at all: the length prefix keeps each in its place. nil for a
    /// suppressed context that is not empty.
    public static func offerShownInput(label: [UInt8], context: [UInt8], contextState: ReplyWire.ContextState) -> [UInt8]? {
        guard contextState != .suppressed || context.isEmpty else { return nil }
        return ApprovalSigning.lengthPrefixed(offerShownDomain, [("label", label), ("context", context),
                                                                 ("contextState", Array(contextState.token.utf8))])
    }

    // MARK: - The reply

    /// The message the paired phone signs for one reply: the domain line,
    /// then `wire`, `pairing`, `slot`, `kind`, `text`, `decided` and
    /// `shown`, length-prefixed. `text` is the SHA-256 of the reply's exact
    /// bytes, never the text. nil for a negative version or time, a
    /// pairing, text digest or shown digest that is not 32 bytes, or a slot
    /// that is not one.
    public static func replyMessage(wireVersion: Int, pairing: [UInt8], slot: [UInt8], kind: ReplyWire.ReplyKind,
                                    textDigest: [UInt8], decided: Int, shown: [UInt8]) -> [UInt8]? {
        guard wireVersion >= 0, isDigest(pairing), ReplyWire.isSlot(slot), isDigest(textDigest), decided >= 0,
              isDigest(shown) else { return nil }
        return ApprovalSigning.lengthPrefixed(replyDomain, [("wire", decimal(wireVersion)), ("pairing", pairing), ("slot", slot),
                                                            ("kind", Array(kind.token.utf8)), ("text", textDigest),
                                                            ("decided", decimal(decided)), ("shown", shown)])
    }

    // MARK: - The status

    /// The message the Mac signs for the one status of an offer: the domain
    /// line, then `wire`, `pairing`, `slot`, `code`, `time` and `reply`,
    /// length-prefixed. `reply` is the SHA-256 of the reply the offer took,
    /// or no bytes, as the code allows (`ReplyWire.StatusCode.allowsReply`).
    /// nil for a negative version or time, a pairing that is not 32 bytes,
    /// a slot that is not one, or a reply digest the code does not allow.
    public static func statusMessage(wireVersion: Int, pairing: [UInt8], slot: [UInt8], code: ReplyWire.StatusCode, time: Int,
                                     replyDigest: [UInt8]) -> [UInt8]? {
        guard wireVersion >= 0, isDigest(pairing), ReplyWire.isSlot(slot), time >= 0,
              code.allowsReply(byteCount: replyDigest.count) else { return nil }
        return ApprovalSigning.lengthPrefixed(statusDomain, [("wire", decimal(wireVersion)), ("pairing", pairing), ("slot", slot),
                                                             ("code", Array(code.token.utf8)), ("time", decimal(time)),
                                                             ("reply", replyDigest)])
    }

    // MARK: - Helpers

    static func isDigest(_ bytes: [UInt8]) -> Bool { bytes.count == ApprovalSigning.digestByteCount }

    /// A non-negative number as base-10 ASCII digits.
    static func decimal(_ value: Int) -> [UInt8] { Array(String(value).utf8) }
}
