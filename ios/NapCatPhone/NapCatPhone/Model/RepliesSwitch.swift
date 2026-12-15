/// The phone's own switch for replies (F4.1, #368): Settings › Replies. Off
/// by default.
///
/// It gates only this phone's side: the offer push subscription, the reply
/// reads and the reply board. It takes effect only on a phone with a
/// committed pairing (every committed key item pins the Mac's key: pairing
/// version 2, `PhoneKeyring`); on any other phone nothing is read, whatever
/// is stored. Off: no offer subscription, no read and an empty board; a
/// subscription this launch made is removed (`ReplyBoard.refresh`). Nothing
/// tells the Mac.
enum RepliesSwitch {
    /// Where the app's own defaults keep the owner's choice (`ReceiverRoot`'s
    /// `@AppStorage`, its one reader).
    static let storageKey = "repliesEnabled"

    /// Whether the switch takes effect: only a stored `true` on a phone with
    /// a committed key. An unpaired phone reads nothing, whatever is stored,
    /// and Settings shows its switch off.
    static func effective(stored: Bool, keyHealth: PhoneKeyring.Health) -> Bool {
        stored && ApprovalsSwitch.isCommitted(keyHealth)
    }
}
