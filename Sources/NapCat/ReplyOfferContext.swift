import CryptoKit
import NapCatWire

// F4 replies: what one reply offer shows (#371). Unwired: nothing in the app
// calls the gate, so no offer is built in this build. Design:
// design/remote-approvals.md, "Replies: the Mac's offer values".
//
// THE GATE (`ReplyOfferContext.shown`): from the label and the tail the link
// claims, and from nothing else, the one value an offer shows: the label,
// the context, the context's state and the shown digest, built together at
// one site (`ReplyOfferShown`). Every byte is the link's claim; nothing here
// makes it more than that.
//
// - The label is kept only when it is ASCII and the label rule admits it as
//   it stands (`ApprovalProjectLabel.admitsOnTheWire`); otherwise the offer
//   has no label. It is never repaired or cut.
// - The context is the end of the tail, byte for byte, or nothing. In this
//   order: the tail is at most `maxTailByteCount` bytes and well-formed
//   UTF-8 as a whole (`ReplyTextPolicy.contextRefusal`); the cut is its
//   longest end that starts on a code point and that the drawn context's
//   rule accepts (`ReplyTextPolicy.shownContextRefusal`, the phone's own
//   rule, its caps counted as the wire counts them); that rule is read once
//   more on the end; then the shown digest is taken over exactly the bytes
//   the record will carry. The state is `shown` when the end is the whole
//   tail and `cut` otherwise. An empty tail, a longer one, or one that is
//   not well-formed UTF-8 anywhere gives no context (`suppressed`). Nothing
//   is added, replaced, removed or normalised.
//
// PURE — no I/O, no log, no clock, no keychain, no CloudKit and no character
// property of the system. The wire's own functions judge every byte; this
// file spells no code point, no table and none of the wire's caps
// (lint-locked).

/// What one offer shows, as the gate built it: the label and the context
/// exactly as the offer's record will carry them, the context's state, and
/// the shown digest, SHA-256 of `ReplySigning.offerShownInput` over exactly
/// those bytes. Built by the gate alone, at one site, through an initializer
/// private to this file. It prints and reflects as its type's name alone.
struct ReplyOfferShown: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The label's bytes, as the link claimed them; empty: none.
    let label: [UInt8]
    /// The context's bytes: an end of the tail the link claimed, byte for
    /// byte; empty: none.
    let context: [UInt8]
    let contextState: ReplyWire.ContextState
    /// SHA-256 of the shown input over `label`, `context` and
    /// `contextState`: the digest the offer's message names.
    let digest: [UInt8]

    fileprivate init(label: [UInt8], context: [UInt8], contextState: ReplyWire.ContextState, digest: [UInt8]) {
        self.label = label
        self.context = context
        self.contextState = contextState
        self.digest = digest
    }

    var description: String { "ReplyOfferShown" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// The offer's context gate. Pure.
enum ReplyOfferContext {
    /// The most bytes of a tail the gate reads: 16 KiB. A longer tail gives
    /// no context.
    static let maxTailByteCount = 16_384

    /// THE gate: the one value an offer shows, from the label and the tail
    /// the link claims. nil only when the wire's shown input refuses the
    /// values, which the gate never builds (a suppressed context is empty).
    static func shown(label: [UInt8], tail: [UInt8]) -> ReplyOfferShown? {
        let kept: [UInt8] = keeps(label: label) ? label : []
        let end = context(of: tail)
        guard let input = ReplySigning.offerShownInput(label: kept, context: end.bytes, contextState: end.state) else { return nil }
        return ReplyOfferShown(label: kept, context: end.bytes, contextState: end.state, digest: Array(SHA256.hash(data: input)))
    }

    /// Whether an offer keeps `label` as it stands: every byte ASCII, and the
    /// label rule admits the text those bytes spell as a frame's label. The
    /// empty label is none.
    static func keeps(label: [UInt8]) -> Bool {
        label.allSatisfy(UTF8.isASCII) && ApprovalProjectLabel.admitsOnTheWire(String(decoding: label, as: UTF8.self))
    }

    /// The context `tail` gives and its state, in order: an empty tail, one
    /// longer than `maxTailByteCount` bytes, or one the context rule refuses
    /// anywhere gives none; then its longest end the drawn context's rule
    /// accepts; then that rule on the end once more. `shown` when the end is
    /// the whole tail, `cut` otherwise.
    static func context(of tail: [UInt8]) -> (bytes: [UInt8], state: ReplyWire.ContextState) {
        guard !tail.isEmpty, tail.count <= maxTailByteCount, ReplyTextPolicy.contextRefusal(tail) == nil,
              let end = longestShownEnd(of: tail), ReplyTextPolicy.shownContextRefusal(end) == nil else { return ([], .suppressed) }
        return (end, end.count == tail.count ? .shown : .cut)
    }

    /// The longest end of `tail` that starts on a code point and that the
    /// drawn context's rule accepts, or nil. Scanning forward over the code
    /// points' starts, it is the first end the rule accepts; as an end the
    /// rule accepts stays accepted with each code point taken off its start,
    /// that first one is found by halving.
    static func longestShownEnd(of tail: [UInt8]) -> [UInt8]? {
        let starts: [Int] = tail.indices.filter { !UTF8.isContinuation(tail[$0]) }
        var low = 0
        var high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if ReplyTextPolicy.shownContextRefusal(Array(tail[starts[middle]...])) == nil {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low < starts.count ? Array(tail[starts[low]...]) : nil
    }
}
