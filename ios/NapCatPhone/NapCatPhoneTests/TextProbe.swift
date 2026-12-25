@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// Reads a view back as it is laid out: each of its texts, line by line,
/// and where it stands (`Text.LayoutKey`, as `VisibleWhitespaceTests` does).
@MainActor enum TextProbe {
    struct Drawn {
        /// The characters of each line, as offsets into the text's UTF-16.
        let lines: [[Int]]
        /// Where each character of each line stands in the view, by the same
        /// offsets.
        let places: [[Int: CGRect]]
        /// Where the text stands in the view.
        let frame: CGRect

        /// The middle of each line's words, without the space it ends in.
        func middles(in text: String) -> [CGFloat] {
            let units = Array(text.utf16)
            return places.map { line in
                let words = line.filter { units.indices.contains($0.key) && units[$0.key] != 0x20 }.values
                return ((words.map(\.minX).min() ?? 0) + (words.map(\.maxX).max() ?? 0)) / 2
            }
        }

        /// How tall its letters stand, line spacing left out: it tells the
        /// text size, however many lines there are.
        var letterHeight: CGFloat { places.flatMap(\.values).map(\.height).max() ?? 0 }

        /// The words of `text`, the string as it is drawn, that stand on more
        /// than one line. A name may break after its hyphen: its parts are
        /// words. AMENDED (#426, deliberate): and at a break point, which
        /// takes one place in the text as a space does (was: after a hyphen
        /// alone).
        func broken(in text: String) -> [String] {
            let hyphen = try! Regex(#"-(?=\p{L})"#)
            var offset = 0
            var cut: [String] = []
            for word in text.components(separatedBy: CharacterSet(charactersIn: " \(AlertSentence.breakPoint)")) {
                for part in word.replacing(hyphen, with: "-\n").components(separatedBy: "\n") {
                    let held = offset..<(offset + part.utf16.count)
                    if lines.filter({ line in line.contains(where: held.contains) }).count != 1 { cut.append(part) }
                    offset = held.upperBound
                }
                offset += 1
            }
            return cut
        }
    }

    private final class Notes {
        var last: [Drawn] = []
    }

    static func read(_ content: some View, width: CGFloat, size: DynamicTypeSize) -> [Drawn] {
        let notes = Notes()
        let renderer = ImageRenderer(content: noted(content, in: notes).environment(\.dynamicTypeSize, size))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.render { _, _ in }
        return notes.last
    }

    /// The texts of a screen that is up, as `read` tells them.
    static func live(_ content: some View, size: CGSize, text: DynamicTypeSize = .large) async throws -> [Drawn] {
        let notes = Notes()
        let live = try LiveView(noted(content, in: notes), size: size, text: text)
        defer { live.close() }
        try await live.run(for: .milliseconds(200))
        return notes.last
    }

    private static func noted(_ content: some View, in notes: Notes) -> some View {
        content.backgroundPreferenceValue(Text.LayoutKey.self) { texts in
            GeometryReader { place in
                let _ = notes.last = texts.map { text in
                    let origin: CGPoint = place[text.origin]
                    let boxes: [CGRect] = text.layout.map { $0.typographicBounds.rect }
                    let box: CGRect = boxes.dropFirst().reduce(boxes.first ?? .zero) { $0.union($1) }
                    // CharacterIndex is a frozen wrapper of that offset.
                    let lines: [[Int]] = text.layout.map { line in
                        line.flatMap { run in run.characterIndices.map { unsafeBitCast($0, to: Int.self) } }
                    }
                    let places: [[Int: CGRect]] = text.layout.map { line in
                        var found: [Int: CGRect] = [:]
                        for run in line {
                            for at in run.indices {
                                let place = run[at..<(at + 1)].typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                                for index in run[at..<(at + 1)].characterIndices { found[unsafeBitCast(index, to: Int.self)] = place }
                            }
                        }
                        return found
                    }
                    return Drawn(lines: lines, places: places, frame: box.offsetBy(dx: origin.x, dy: origin.y))
                }
                Color.clear
            }
        }
    }

    /// The view as a picture, at one point a pixel unless told otherwise.
    static func picture(_ content: some View, width: CGFloat, size: DynamicTypeSize = .large, scheme: ColorScheme = .light,
                        scale: CGFloat = 1) -> Picture? {
        let renderer = ImageRenderer(content: content.environment(\.dynamicTypeSize, size).environment(\.colorScheme, scheme))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = scale
        return renderer.cgImage.map(Picture.init)
    }
}

/// A picture's pixels, sRGB, 8 bits each.
struct Picture {
    let width: Int, height: Int
    /// Red, green, blue, alpha; row by row from the top.
    private let bytes: [UInt8]

    init(_ image: CGImage) {
        let (wide, high) = (image.width, image.height)
        var drawn = [UInt8](repeating: 0, count: wide * high * 4)
        drawn.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        }
        (width, height, bytes) = (wide, high, drawn)
    }

    func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 3] }

    /// Whether the pixel is `rgb`, opaque, give or take `slack` a channel
    /// (color matching rounds, and not alike on every simulator).
    func isNear(_ rgb: UInt32, _ x: Int, _ y: Int, slack: Int = 3) -> Bool {
        count(rgb, x: x..<(x + 1), y: y, slack: slack) == 1
    }

    /// Whether the rows (all, unless told otherwise) show the same picture:
    /// at most one pixel in two thousand is off by more than four steps in a
    /// channel, since two drawings of one view may round apart. It tells a
    /// block, a line of text or the cat that moved, came or went; a test that
    /// looks for something smaller names its rows, or counts its pixels.
    func looksLike(_ other: Picture, in range: Range<Int>? = nil) -> Bool {
        guard width == other.width, height == other.height else { return false }
        let rows = range ?? 0..<height
        let off: Int = bytes.withUnsafeBufferPointer { mine in
            other.bytes.withUnsafeBufferPointer { theirs in
                var found = 0
                for pixel in (rows.lowerBound * width)..<(rows.upperBound * width) {
                    let at = pixel * 4
                    if (at..<(at + 4)).contains(where: { abs(Int(mine[$0]) - Int(theirs[$0])) > 4 }) { found += 1 }
                }
                return found
            }
        }
        return off <= rows.count * width / 2000
    }

    /// How many pixels of a row are `rgb`.
    func count(_ rgb: UInt32, x: Range<Int>, y: Int, slack: Int = 3) -> Int {
        let red = Int(rgb >> 16) & 0xFF, green = Int(rgb >> 8) & 0xFF, blue = Int(rgb) & 0xFF
        return bytes.withUnsafeBufferPointer { all in
            var at = (y * width + x.lowerBound) * 4, found = 0
            let end = (y * width + x.upperBound) * 4
            while at < end {
                if all[at + 3] == 255, abs(Int(all[at]) - red) <= slack, abs(Int(all[at + 1]) - green) <= slack,
                   abs(Int(all[at + 2]) - blue) <= slack { found += 1 }
                at += 4
            }
            return found
        }
    }

    /// The rows that hold at least `count` pixels of `rgb`.
    func rows(holding rgb: UInt32, atLeast least: Int = 1, in range: Range<Int>? = nil, slack: Int = 3) -> [Int] {
        (range ?? 0..<height).filter { count(rgb, x: 0..<width, y: $0, slack: slack) >= least }
    }

    /// The rows on which something can be seen once the picture lies on
    /// `ground`, however faint it is: a pixel at least eight steps off the
    /// ground in a channel (a cat at a twentieth of his strength is).
    func rows(seenOn ground: UInt32) -> [Int] {
        let under: [Int] = [Int(ground >> 16) & 0xFF, Int(ground >> 8) & 0xFF, Int(ground) & 0xFF]
        return (0..<height).filter { y in
            (0..<width).contains { x in
                let at: Int = (y * width + x) * 4
                let alpha = Int(bytes[at + 3])
                // The bytes are premultiplied: what is on top, plus what
                // shows through it, against the ground.
                return (0..<3).contains { abs(Int(bytes[at + $0]) - under[$0] * alpha / 255) >= 8 }
            }
        }
    }

    /// The rows that hold a shape: a pixel more than half covered.
    var inkedRows: [Int] { (0..<height).filter { y in (0..<width).contains { alpha($0, y) > 127 } } }
}

/// A view on screen in a window of its own, for what only a live view does:
/// scrolling, and running its tasks.
@MainActor final class LiveView {
    let window: UIWindow
    private let host: UIViewController

    init(_ content: some View, size: CGSize, text: DynamicTypeSize = .large) throws {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = .light
        host = UIHostingController(rootView: content.environment(\.dynamicTypeSize, text))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
    }

    func close() { window.isHidden = true }

    var view: UIView { host.view }

    var scrollView: UIScrollView? { Self.scrollView(in: host.view) }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap(scrollView).first
    }

    /// How far down the window the scroll view's content starts at rest.
    var listTop: CGFloat? {
        scrollView.map { $0.convert($0.bounds, to: window).minY + $0.adjustedContentInset.top }
    }

    /// Lets the view run for `time`: its layout and its tasks settle.
    func run(for time: Duration = .milliseconds(100)) async throws {
        try await Task.sleep(for: time)
        window.layoutIfNeeded()
    }

    /// The screen's pixels a point, as `picture` draws them.
    var scale: CGFloat { window.traitCollection.displayScale }

    /// Lets the view run for `time`, then draws it, pixel for pixel.
    func picture(after time: Duration = .milliseconds(100)) async throws -> Picture {
        try await run(for: time)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return Picture(try #require(image.cgImage))
    }
}
