// NapCatWire — F4 remote approvals: the CANONICAL BYTES of pairing v2 (issue
// #351). Design: design/remote-approvals.md, "Domains".
//
// Pairing v2 binds BOTH keys: the phone's new signing key (P) and the Mac's
// own per-pairing signing key (M), which the Mac's QR code carries next to
// the nonce. The confirmation, the proof and the pairing digest (the code
// both devices show) are taken over the two keys together.
//
// PURE — no imports, no I/O, no clock, no randomness: byte assembly and
// strict reading only, over v1's canonical core (`ApprovalSigning`), which
// stays as it is. The wire checks each key's FORM: 65 bytes, the first 0x04
// (x9.63), and that the two keys of a message differ. Each app checks that
// a key is a P-256 point, with CryptoKit, before it uses one. The hashing,
// the HMAC and the ECDSA signing and checking stay in the apps, as for v1.
// `PairingV2VectorTests` pins the bytes built here AND the digests, MACs and
// one signature the apps take of them, row for row, on BOTH devices.
//
// A builder REFUSES (nil) any value outside its form, and a reader refuses
// anything but the one canonical form: nothing is escaped or repaired.

/// The pairing v2 formats, shared byte for byte by the phone and the Mac.
public enum PairingV2 {
    // MARK: - Domains (frozen)

    /// The QR payload's prefix (before its `:`).
    public static let payloadDomain = "napcat-pair-v2"
    /// The label hashed in front of the nonce to name the pairing response's
    /// record: SHA-256(label || nonce), as lowercase hex.
    public static let nameLabel = "napcat-pair-name-v2"
    /// The first line of the confirmation message (the HMAC keyed by the
    /// nonce).
    public static let confirmDomain = "napcat-pair-confirm-v2"
    /// The first line of the proof message (the phone key's signature).
    public static let proofDomain = "napcat-pair-proof-v2"
    /// The first line of the pairing digest's input: SHA-256 of it is the
    /// digest the code both devices show is cut from.
    public static let keysDomain = "napcat-pair-keys-v2"
    /// The first line of the phone's stored key item: its key block and the
    /// Mac key it trusts, kept together.
    public static let phoneItemDomain = "napcat-pair-phone-v2"
    /// The first line of the message the Mac signs once with a new key and
    /// checks with its public half before the code is drawn. Local only: it
    /// is never written anywhere, and no reader accepts it.
    public static let selfTestDomain = "napcat-pair-selftest-v2"

    /// The domains of the messages and the item built here.
    public static let domains = [payloadDomain, nameLabel, confirmDomain, proofDomain, keysDomain, phoneItemDomain,
                                 selfTestDomain]

    // MARK: - Sizes

    /// The Mac key in the QR payload: 65 bytes as unpadded base64url.
    public static let macKeyCharacterCount = 87
    /// The whole QR payload: the prefix and its `:`, the nonce, the `.`,
    /// the Mac key. 146 ASCII bytes.
    public static let payloadByteCount = payloadPrefix.count + ApprovalSigning.pairingNonceCharacterCount + 1
        + macKeyCharacterCount
    /// The largest key block a phone item holds.
    public static let maxKeyBlockByteCount = 4_096
    /// The longest legal phone item (a block of `maxKeyBlockByteCount`
    /// bytes): a longer input is refused before it is parsed.
    public static let maxPhoneItemByteCount = lengthPrefixedByteCount(
        phoneItemDomain, [(keyField, maxKeyBlockByteCount), (macField, ApprovalSigning.publicKeyByteCount)])

    // MARK: - The pairing QR payload

    /// `napcat-pair-v2:`, the nonce as unpadded base64url (43 characters),
    /// `.`, then the Mac key as unpadded base64url (87 characters). nil
    /// unless the nonce is 32 bytes and the key an x9.63 P-256 public key.
    public static func payload(nonce: [UInt8], macKey: [UInt8]) -> String? {
        guard nonce.count == ApprovalSigning.pairingNonceByteCount, ApprovalSigning.isPublicKey(macKey) else { return nil }
        return payloadDomain + ":" + ApprovalSigning.base64URL(nonce) + "." + ApprovalSigning.base64URL(macKey)
    }

    /// The nonce and the Mac key a scanned payload carries, read strictly
    /// and by position: exactly 146 bytes; the prefix; 43 characters; the
    /// `.` at its one offset; 87 characters. Each part is in the base64url
    /// alphabet and in its one canonical form, the nonce 32 bytes, the key
    /// 65 bytes with the first 0x04. Anything else is nil.
    public static func readPayload(_ payload: String) -> (nonce: [UInt8], macKey: [UInt8])? {
        let bytes = Array(payload.utf8)
        guard bytes.count == payloadByteCount, bytes.starts(with: payloadPrefix) else { return nil }
        let nonceEnd = payloadPrefix.count + ApprovalSigning.pairingNonceCharacterCount
        guard bytes[nonceEnd] == payloadSeparator,
              let nonce = canonical(Array(bytes[payloadPrefix.count..<nonceEnd]), byteCount: ApprovalSigning.pairingNonceByteCount),
              let macKey = canonical(Array(bytes[(nonceEnd + 1)...]), byteCount: ApprovalSigning.publicKeyByteCount),
              ApprovalSigning.isPublicKey(macKey) else { return nil }
        return (nonce, macKey)
    }

    // MARK: - The pairing response

    /// What the pairing response's record name is the SHA-256 of: the label
    /// then the nonce, with no separator (the name itself is
    /// `ApprovalSigning.pairingRecordName(digest:)`). nil unless the nonce
    /// is 32 bytes.
    public static func recordNameInput(nonce: [UInt8]) -> [UInt8]? {
        guard nonce.count == ApprovalSigning.pairingNonceByteCount else { return nil }
        return Array(nameLabel.utf8) + nonce
    }

    /// The message the confirmation is an HMAC-SHA256 of, keyed by the
    /// nonce: the domain line, then `wireVersion`, `phoneKey` and `macKey`,
    /// each as `<name>:<byte count>\n<bytes>\n`. nil for a negative version,
    /// a key that is not an x9.63 P-256 public key, or two equal keys.
    public static func confirmationMessage(wireVersion: Int, phoneKey: [UInt8], macKey: [UInt8]) -> [UInt8]? {
        guard wireVersion >= 0, areTwoKeys(phoneKey, macKey) else { return nil }
        return ApprovalSigning.lengthPrefixed(confirmDomain, [("wireVersion", Array(String(wireVersion).utf8)),
                                                              (phoneKeyField, phoneKey), (macKeyField, macKey)])
    }

    /// The message the phone's new key signs to prove it holds the private
    /// half: the domain line, then `nonce`, `phoneKey` and `macKey`,
    /// length-prefixed. nil unless the nonce is 32 bytes and the keys two
    /// distinct x9.63 P-256 public keys.
    public static func proofMessage(nonce: [UInt8], phoneKey: [UInt8], macKey: [UInt8]) -> [UInt8]? {
        guard nonce.count == ApprovalSigning.pairingNonceByteCount, areTwoKeys(phoneKey, macKey) else { return nil }
        return ApprovalSigning.lengthPrefixed(proofDomain, [("nonce", nonce), (phoneKeyField, phoneKey), (macKeyField, macKey)])
    }

    // MARK: - The pairing digest

    /// What the pairing digest is the SHA-256 of: the domain line, then
    /// `phoneKey` and `macKey`, length-prefixed, in that order. The code
    /// both devices show is `PairingFingerprint(digest:)` of that digest;
    /// the Mac takes it from the phone key it fetched and its own key, the
    /// phone from its own key and the Mac key it scanned. nil unless the
    /// keys are two distinct x9.63 P-256 public keys.
    public static func pairingDigestInput(phoneKey: [UInt8], macKey: [UInt8]) -> [UInt8]? {
        guard areTwoKeys(phoneKey, macKey) else { return nil }
        return ApprovalSigning.lengthPrefixed(keysDomain, [(phoneKeyField, phoneKey), (macKeyField, macKey)])
    }

    // MARK: - The Mac's self-test

    /// The message the Mac signs with a new key and checks with its public
    /// half: the domain line, then `nonce`, length-prefixed. nil unless the
    /// nonce is 32 bytes.
    public static func selfTestMessage(nonce: [UInt8]) -> [UInt8]? {
        guard nonce.count == ApprovalSigning.pairingNonceByteCount else { return nil }
        return ApprovalSigning.lengthPrefixed(selfTestDomain, [("nonce", nonce)])
    }

    // MARK: - The phone's key item

    /// The data of the phone's key item: the domain line, then `key` (the
    /// key's stored block, 1 to 4,096 bytes) and `mac` (the Mac key it
    /// trusts), length-prefixed, so the two are stored and swapped
    /// together. nil for a block outside 1 to 4,096 bytes or a Mac key that
    /// is not an x9.63 P-256 public key.
    public static func phoneItem(keyBlock: [UInt8], macKey: [UInt8]) -> [UInt8]? {
        guard (1...maxKeyBlockByteCount).contains(keyBlock.count), ApprovalSigning.isPublicKey(macKey) else { return nil }
        return ApprovalSigning.lengthPrefixed(phoneItemDomain, [(keyField, keyBlock), (macField, macKey)])
    }

    /// The key block and the Mac key a phone item holds, read strictly: no
    /// longer than the longest legal item, checked first; the exact domain
    /// line; `key` then `mac` and nothing after. Each count is base-10
    /// digits with no leading zero, judged before any byte of its value is
    /// taken: `key` 1 to 4,096 bytes, `mac` 65 bytes with the first 0x04.
    /// Anything else is nil.
    public static func readPhoneItem(_ item: [UInt8]) -> (keyBlock: [UInt8], macKey: [UInt8])? {
        guard item.count <= maxPhoneItemByteCount else { return nil }
        let head = Array(phoneItemDomain.utf8) + [ApprovalSigning.lineFeed]
        guard item.starts(with: head) else { return nil }
        var offset = head.count
        guard let keyBlock = field(keyField, max: maxKeyBlockByteCount, in: item, at: &offset),
              let macKey = field(macField, max: ApprovalSigning.publicKeyByteCount, in: item, at: &offset),
              offset == item.count, ApprovalSigning.isPublicKey(macKey) else { return nil }
        return (keyBlock, macKey)
    }

    // MARK: - Helpers

    static let payloadPrefix = Array((payloadDomain + ":").utf8)
    static let payloadSeparator = UInt8(ascii: ".")
    static let phoneKeyField = "phoneKey"
    static let macKeyField = "macKey"
    static let keyField = "key"
    static let macField = "mac"

    /// Two x9.63 P-256 public keys, and not the same key.
    static func areTwoKeys(_ phoneKey: [UInt8], _ macKey: [UInt8]) -> Bool {
        ApprovalSigning.isPublicKey(phoneKey) && ApprovalSigning.isPublicKey(macKey) && phoneKey != macKey
    }

    /// The bytes an unpadded base64url part holds, when they are exactly
    /// `byteCount` bytes and the part is their one canonical encoding.
    static func canonical(_ characters: [UInt8], byteCount: Int) -> [UInt8]? {
        guard let bytes = ApprovalSigning.base64URLDecoded(characters), bytes.count == byteCount,
              Array(ApprovalSigning.base64URL(bytes).utf8) == characters else { return nil }
        return bytes
    }

    /// One `<name>:<count>\n<bytes>\n` field at `offset`, its count 1 to
    /// `max`; `offset` moves past it. The count's digits are read and
    /// judged before any byte of the value is taken, and never more than
    /// `max`'s own number of digits.
    static func field(_ name: String, max: Int, in item: [UInt8], at offset: inout Int) -> [UInt8]? {
        let label = Array((name + ":").utf8)
        guard item[offset...].starts(with: label) else { return nil }
        var cursor = offset + label.count
        let maxDigits = String(max).utf8.count
        var count = 0
        var digits = 0
        while cursor < item.count, digits < maxDigits, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(item[cursor]) {
            if digits == 1, count == 0 { return nil }
            count = count * 10 + Int(item[cursor] - UInt8(ascii: "0"))
            digits += 1
            cursor += 1
        }
        guard digits > 0, (1...max).contains(count), cursor < item.count, item[cursor] == ApprovalSigning.lineFeed,
              item.count - (cursor + 1) >= count + 1, item[cursor + 1 + count] == ApprovalSigning.lineFeed else { return nil }
        offset = cursor + 1 + count + 1
        return Array(item[(cursor + 1)..<(cursor + 1 + count)])
    }

    /// The byte count of a length-prefixed message with these field sizes.
    static func lengthPrefixedByteCount(_ domain: String, _ fields: [(name: String, count: Int)]) -> Int {
        fields.reduce(domain.utf8.count + 1) { $0 + $1.name.utf8.count + 1 + String($1.count).utf8.count + 1 + $1.count + 1 }
    }
}
