// NapCatWire — the project a session alert may name, while the Mac's switch
// for project names is on: the last part of the session's folder name, by
// the project label rule (`ApprovalProjectLabel`).
//
// PURE — no imports, no I/O: the caller reads the file the busy hook keeps
// and hands its bytes in, with the alert topic the send is about to use.
//
// Two types, so that a name cannot reach an alert untested:
// - `UntestedProjectName` is what the file gave. Its text stays in this
//   target: all an app can do with it is hold it, compare it and ask for
//   the label.
// - `AlertProjectLabel` is a name that passed. It has one maker, which gives
//   no label unless every one of its conditions holds.
// Both describe, debug-describe and reflect as fixed text, so neither shows
// a name in a log line, a dump or a test failure.

/// A name read from a session's project file, not yet tested for an alert.
public struct UntestedProjectName: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The project label rule's own label for those bytes, never empty.
    let text: String

    /// The label the rule gives for `bytes`, the whole content of a project
    /// file; nil where it gives none. Bytes that are not text hold a
    /// character the rule refuses.
    public init?(fileBytes bytes: [UInt8]) {
        let label: String = ApprovalProjectLabel.label(forProjectRoot: String(decoding: bytes, as: UTF8.self))
        guard !label.isEmpty else { return nil }
        text = label
    }

    /// The label an alert may carry, tested with the topic of the very send
    /// it is for (`topicBytes`; nil: the topic is not known whole, so it
    /// cannot be looked for); nil where the maker refuses it.
    public func label(topicBytes: [UInt8]?) -> AlertProjectLabel? {
        AlertProjectLabel.make(text, topic: topicBytes.map(ApprovalFloorTopic.value) ?? .unreadable)
    }

    public var description: String { "project name (redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// The project label of one session alert.
public struct AlertProjectLabel: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The label's exact bytes: what stands between the sentence's quotation
    /// marks and in the record's `project` field.
    public let text: String

    private init(tested text: String) {
        self.text = text
    }

    /// The ONE maker, and the one place that decides whether an alert may
    /// carry a name. Every condition must hold, or there is no label:
    /// - the text is not empty;
    /// - the project label rule admits it on the wire as it stands;
    /// - no `.` in it stands between two ASCII letters or digits;
    /// - the alert topic is known not to be in it (`ApprovalFloor`): none is
    ///   set, or its bytes are known and the label does not hold them.
    static func make(_ text: String, topic: ApprovalFloorTopic) -> AlertProjectLabel? {
        guard !text.isEmpty else { return nil }
        guard ApprovalProjectLabel.admitsOnTheWire(text) else { return nil }
        guard !hasDotBetweenLettersOrDigits(text) else { return nil }
        guard ApprovalFloor.isClear(ofTopic: topic, label: text) else { return nil }
        return AlertProjectLabel(tested: text)
    }

    /// Whether any `.` of `text` has an ASCII letter or digit directly before
    /// it and directly after it.
    private static func hasDotBetweenLettersOrDigits(_ text: String) -> Bool {
        let bytes: [UInt8] = Array(text.utf8)
        return bytes.indices.dropFirst().dropLast().contains { index in
            bytes[index] == UInt8(ascii: ".") && isLetterOrDigit(bytes[index - 1]) && isLetterOrDigit(bytes[index + 1])
        }
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"):
            return true
        default:
            return false
        }
    }

    public var description: String { "project label (redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
