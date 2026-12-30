/// What the main screen says of this iPhone's pairing (#453), in the caption
/// register: how it stands, and what to do next. Nothing on a paired iPhone.
/// Its severity is the one Settings gives the same state. The words an open
/// prompt has for a state are that prompt's own; the main screen has its own
/// where the prompt's speak of the prompt itself, and where the prompt has none.
enum PairingLine {
    static func line(for key: PhoneKeyring.Health, _ kind: BiometryKind?) -> PhoneLine? {
        switch key {
        case .paired:
            return nil
        case .enrollmentChanged:
            return kind.map(PendingRequestScreen.enrollmentChanged)
                ?? PhoneLine(text: "Changed — your biometrics changed since pairing; if answering fails, pair again with your Mac",
                             severity: .warning)
        case .unpaired(.neverPaired):
            return PhoneLine(text: "Unpaired — pair this iPhone with your Mac to answer prompts here", severity: .info)
        case .unpaired(.unreadable):
            return PhoneLine(text: "Unpaired — this iPhone couldn't read its key; if this stays, pair again with your Mac",
                             severity: .warning)
        case .unpaired(let reason):
            return PendingRequestScreen.unpaired(reason, kind)
        }
    }
}
