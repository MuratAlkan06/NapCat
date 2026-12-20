// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship. JavaScriptCore stands in this one file.
import AppKit
import JavaScriptCore
@testable import NapCatWire
import Testing

/// The escaped form against a JavaScript engine (#377): in a JavaScriptCore
/// context a tail and a reply's text are built as plain objects with their
/// members in the frames' order, and `JSON.stringify` followed by one
/// replace gives the writer's line, byte for byte. The script is one fixed
/// ASCII function, evaluated once; each text is handed to it as a value,
/// never written into script text; a JavaScript exception fails the test.
@Suite struct ReplyFramesEngineTests {
    /// The one script. Its replace escapes every UTF-16 code unit from
    /// U+007F up as a backslash, `u` and four lowercase hex digits; with no
    /// `u` flag each half of a pair is matched alone.
    static let script: String = scriptHead
        + "  return JSON.stringify(s).replace(/[\\u007f-\\uffff]/g, c => \"\\\\u\" + c.charCodeAt(0).toString(16).padStart(4, \"0\"));\n"
        + "})"
    /// The script's first two lines.
    static let scriptHead: String = "(function (frame, slot, text) {\n"
        + "  var s = slot === null ? { frame: frame, text: text } : { frame: frame, slot: slot, text: text };\n"

    @Test func theEscapedFormIsTheEnginesSpelling() throws {
        #expect(Self.script.utf8.allSatisfy { ($0 >= 0x20 && $0 <= 0x7E) || $0 == 0x0A }, "the script is ASCII")
        let context = try #require(JSContext())
        let function = try #require(context.evaluateScript(Self.script))
        #expect(context.exception == nil, "\(String(describing: context.exception))")
        let slot = try #require(ReplyFrames.Slot(ReplyFramesVectors.slotBytes))
        // The classes of the pinned spellings, then seeded texts drawn from
        // every class (seed 0x5B17_F2A3_0003).
        var texts: [[UInt8]] = [[0x22], [0x5C], [0x08], [0x0C], [0x0A], [0x0D], [0x09], [0x1B], [0x7F], ReplyFramesTests.utf8(0xE9),
                                ReplyFramesTests.utf8(0x20AC), ReplyFramesTests.utf8(0x2028), ReplyFramesTests.utf8(0x1F600),
                                Array("a/b".utf8), ReplyFramesTests.utf8(0xFFFF), ReplyFramesTests.utf8(0xFFFE), ReplyFramesTests.utf8(0x10FFFF),
                                ReplyFramesTests.utf8(0xFEFF), [0x01, 0x1F, 0x20, 0x7E], ReplyFramesVectors.replyTextBytes,
                                ReplyFramesVectors.tailTextBytes]
        var random = ReplyFramesTests.SplitMix(state: 0x5B17_F2A3_0003)
        for _ in 0..<2_000 {
            texts.append(ReplyFramesTests.seededText(&random, minimum: 1, maximum: ReplyFrames.maxReplyTextByteCount))
        }
        var failures: [String] = []
        var compared = 0
        for text in texts {
            let string: String = String(decoding: text, as: UTF8.self)
            let tail = try #require(ReplyFrames.TailText(text))
            let tailLine: String? = function.call(withArguments: ["tail", NSNull(), string])?.toString()
            if tailLine != ReplyFrames.line(.tail(tail), form: .escaped) { failures.append("tail: \(text.prefix(16))") }
            let reply = try #require(ReplyFrames.ReplyText(text))
            let replyLine: String? = function.call(withArguments: ["commit", ReplyFramesVectors.slotHex, string])?.toString()
            if replyLine != ReplyFrames.line(.replyText(slot: slot, text: reply), form: .escaped) { failures.append("reply: \(text.prefix(16))") }
            if context.exception != nil { failures.append("an exception: \(String(describing: context.exception))") }
            compared += 2
        }
        #expect(compared == 2 * texts.count && texts.count > 2_000, "vacuity: \(compared) lines compared")
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }
}
