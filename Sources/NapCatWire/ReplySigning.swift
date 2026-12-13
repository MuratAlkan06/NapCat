// NapCatWire — F4 replies: the signing domains of the reply messages (issue
// #357). Design: design/remote-approvals.md, "Domains".
//
// Four domains, one per message: the offer (signed by the Mac's per-pairing
// key), the offer as shown (hashed), the reply (signed by the paired
// phone's key) and the status (signed by the Mac). No domain begins
// another, or any earlier one. The builders come with the reply wire's
// core; nothing is built under these names yet.
//
// PURE — no imports, no I/O, no clock, no randomness.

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

    /// The four reply domains, in this order.
    public static let domains = [offerDomain, offerShownDomain, replyDomain, statusDomain]
}
