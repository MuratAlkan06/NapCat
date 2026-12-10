// NapCatWire — F4 remote approvals: the iPhone's reader for a forwarded
// prompt's copy, which gives the request screen the command it draws in a
// field of its own. Design: design/remote-approvals.md ("The phone draws
// the command").
//
// PURE — no imports, no I/O, no clock. The copy is read with the strict
// reader the Mac's gate reads a preview with (`ApprovalPreview`), and with
// no other parser. A prompt this reader gives nothing for is not held on
// the phone: it is not listed and takes no answer (fail closed).

/// A forwarded Bash prompt's command, decoded from the record's copy, with
/// the two arguments the screen says in fixed words under it. Only
/// `decode` builds one.
public struct ApprovalDecodedCommand: Equatable, Sendable {
    /// The command, exactly as decoded: 1 to `ApprovalGate.maxCommandBytes`
    /// bytes, each a printable ASCII character or a line feed, not blank.
    public let command: String
    /// The timeout the copy states, in milliseconds (1 to
    /// `ApprovalGate.maxTimeoutMilliseconds`); nil when it states none.
    public let timeoutMilliseconds: Int?
    /// Whether the copy says the command runs in the background (`true`);
    /// an absent member is `false`.
    public let runsInBackground: Bool

    private init(command: String, timeoutMilliseconds: Int?, runsInBackground: Bool) {
        self.command = command
        self.timeoutMilliseconds = timeoutMilliseconds
        self.runsInBackground = runsInBackground
    }

    /// The members the reader knows, by name: the Bash row's arguments that
    /// leave the Mac. Any other member refuses the copy.
    static let commandName = "command"
    static let timeoutName = "timeout"
    static let backgroundName = "run_in_background"
    static let sandboxName = "dangerouslyDisableSandbox"
    static let memberNames = [commandName, timeoutName, backgroundName, sandboxName]

    private static let space = UInt8(ascii: " ")
    private static let lineFeed = UInt8(ascii: "\n")

    /// The command a prompt record's three shown fields give, or nil. Nil
    /// unless all of these hold, checked in this order:
    /// 1. the copy is at most `ApprovalGate.maxPreviewBytes` bytes and
    ///    `ApprovalGate.maxPreviewScalars` scalars, before it is read;
    /// 2. the tool name's bytes are exactly `Bash`;
    /// 3. the project label is one a frame may carry
    ///    (`ApprovalProjectLabel.admitsOnTheWire`);
    /// 4. the copy is one strict object (`ApprovalPreview.parseObject`);
    /// 5. its members: `command`, a string; `timeout`, if present, a whole
    ///    number of milliseconds the gate forwards; `run_in_background`, if
    ///    present, `true` or `false`; `dangerouslyDisableSandbox`, if
    ///    present, `false`; no other member and no other kind of value;
    /// 6. the command is 1 to `ApprovalGate.maxCommandBytes` bytes, each
    ///    0x20 to 0x7E or a line feed, at least one neither a space nor a
    ///    line feed.
    /// So a tab, a carriage return, every other control character, DEL and
    /// everything outside ASCII refuse the copy: none is ever drawn.
    public static func decode(toolName: String, inputPreview: String, projectLabel: String) -> ApprovalDecodedCommand? {
        guard inputPreview.utf8.count <= ApprovalGate.maxPreviewBytes,
              inputPreview.unicodeScalars.count <= ApprovalGate.maxPreviewScalars else { return nil }
        guard toolName.utf8.elementsEqual(ApprovalTool.bash.rawValue.utf8) else { return nil }
        guard ApprovalProjectLabel.admitsOnTheWire(projectLabel) else { return nil }
        guard let members = ApprovalPreview.parseObject(inputPreview) else { return nil }
        var command: String?
        var timeout: Int?
        var background = false
        for member in members {
            switch member.value {
            case .string(let text) where named(member, commandName):
                command = text
            case .number(let literal) where named(member, timeoutName):
                guard ApprovalGate.isMilliseconds(Array(literal.utf8)), let value = Int(literal) else { return nil }
                timeout = value
            case .bool(let flag) where named(member, backgroundName):
                background = flag
            case .bool(false) where named(member, sandboxName):
                break
            default:
                return nil
            }
        }
        guard let command, isDrawable(Array(command.utf8)) else { return nil }
        return ApprovalDecodedCommand(command: command, timeoutMilliseconds: timeout, runsInBackground: background)
    }

    /// Whether `member`'s key is `name`, byte for byte.
    private static func named(_ member: PreviewMember, _ name: String) -> Bool {
        member.key.utf8.elementsEqual(name.utf8)
    }

    /// 1 to `ApprovalGate.maxCommandBytes` bytes, each printable ASCII or a
    /// line feed, at least one neither a space nor a line feed.
    private static func isDrawable(_ bytes: [UInt8]) -> Bool {
        guard (1...ApprovalGate.maxCommandBytes).contains(bytes.count) else { return false }
        guard bytes.allSatisfy({ ($0 >= 0x20 && $0 <= 0x7E) || $0 == lineFeed }) else { return false }
        return bytes.contains { $0 != space && $0 != lineFeed }
    }
}
