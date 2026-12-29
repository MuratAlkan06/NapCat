@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// A live screen's buttons as VoiceOver has them: their words, where each is
/// on the screen, and their activation, which is VoiceOver's own way in.
@MainActor enum Accessible {
    /// What a test hands a screen that has no need of the shield's clock.
    nonisolated static let terms = TouchTerms(clock: .system, isActive: true)

    /// SwiftUI makes its elements only while an assistive technology or a UI
    /// test asks for them: `work` runs as if one did.
    static func on(_ work: @MainActor () async throws -> Void) async throws {
        let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let set = unsafeBitCast(try #require(dlsym(library, "_AXSSetAutomationEnabled")), to: (@convention(c) (Int32) -> Void).self)
        let get = unsafeBitCast(try #require(dlsym(library, "_AXSAutomationEnabled")), to: (@convention(c) () -> Int32).self)
        let before: Int32 = get()
        set(1)
        defer { set(before) }
        try await work()
    }

    private static func elements(_ node: NSObject, _ depth: Int = 0) -> [NSObject] {
        if node.isAccessibilityElement { return [node] }
        guard depth < 80, !node.accessibilityElementsHidden else { return [] }
        let count: Int = node.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            return (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }.flatMap { elements($0, depth + 1) }
        }
        return (node as? UIView)?.subviews.filter { !$0.isHidden }.flatMap { elements($0, depth + 1) } ?? []
    }

    /// Everything on the screen, in the order VoiceOver has it in.
    static func words(_ window: UIWindow) -> [String] {
        elements(window).compactMap(\.accessibilityLabel)
    }

    /// The buttons whose words begin so, from the top.
    static func buttons(_ window: UIWindow, _ words: String = "") -> [NSObject] {
        elements(window).filter { $0.accessibilityTraits.contains(.button) && ($0.accessibilityLabel ?? "").hasPrefix(words) }
            .sorted { $0.accessibilityFrame.minY < $1.accessibilityFrame.minY }
    }

    /// Where what VoiceOver reads as `words` is on the screen: the last, where
    /// more than one is.
    static func frame(of words: String, in window: UIWindow) -> CGRect? {
        elements(window).last { $0.accessibilityLabel == words }?.accessibilityFrame
    }

    /// Where the lowest thing VoiceOver finds in `view` ends, in the window.
    static func lowest(in view: UIView) -> CGFloat? {
        elements(view).map(\.accessibilityFrame.maxY).max()
    }

    /// The headings on the screen: on a prompt's sheet the bar's title alone.
    static func headings(_ window: UIWindow) -> [NSObject] {
        elements(window).filter { $0.accessibilityTraits.contains(.header) }
    }

    /// Where each gated button is on the screen, by its words: as it is laid
    /// out (VoiceOver's own frames are widened to whole pixels).
    static func frames(_ window: UIWindow) -> [String: CGRect] {
        let places: [(String, CGRect)] = buttons(window).compactMap { button in
            place(of: button, in: window).map { (button.accessibilityLabel ?? "", $0.convert($0.bounds, to: nil)) }
        }
        return Dictionary(places) { first, _ in first }
    }

    /// The place readers' views: one for each gated button there is.
    static func places(_ window: UIWindow) -> [UIView] {
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        return all(window).filter { $0.next is PlaceReader.Controller }
    }

    /// The one that stands where `button` does.
    private static func place(of button: NSObject, in window: UIWindow) -> UIView? {
        places(window).first { abs($0.convert($0.bounds, to: nil).midY - button.accessibilityFrame.midY) < 1 }
    }

    /// Lets the screen run until `done`, for ten seconds at most: a slow
    /// machine takes as long as it needs. Says whether it came to it.
    static func wait(_ live: LiveView, until done: () throws -> Bool) async throws -> Bool {
        for _ in 0..<200 {
            if try done() { return true }
            try await live.run(for: .milliseconds(50))
        }
        return try done()
    }

    /// Lets the screen run until each gated button on it has come to stand, by
    /// its gate's own word, and a moment more. The system says so in its own
    /// time; an answer's time does not begin before.
    static func settle(_ live: LiveView) async throws {
        let stand: Bool = try await wait(live) {
            places(live.window).compactMap { ($0.next as? PlaceReader.Controller)?.gate }.allSatisfy { Mirror(reflecting: $0).descendant("isAtRest") as? Bool == true }
        }
        try #require(stand, "each gated button has come to stand")
        try await live.run()
    }

    // MARK: A touch

    /// A finger that came down at `moment`, at `point` of the window.
    private final class Finger: UITouch {
        private let moment: TimeInterval
        private let point: CGPoint
        init(at moment: TimeInterval, _ point: CGPoint) {
            (self.moment, self.point) = (moment, point)
            super.init()
        }
        override var timestamp: TimeInterval { moment }
        override func location(in view: UIView?) -> CGPoint { view?.convert(point, from: nil) ?? point }
    }

    /// A finger the system hands to `button`, down from `began` on at `point`
    /// of the window (the button's middle unless told otherwise), that leaves
    /// after `during`: what the system does with it, in its order. It tells
    /// the button's reader of the touch (SwiftUI makes one as a real touch
    /// comes; this is its twin, on the same gate), and activates the button as
    /// the finger leaves.
    static func touch(_ button: NSObject, in window: UIWindow, began: TimeInterval, at point: CGPoint? = nil, during: () -> Void = {}) throws {
        let spot = try #require(place(of: button, in: window))
        let controller = try #require(spot.next as? PlaceReader.Controller)
        let reader = TouchReader.Recognizer(gate: controller.gate)
        let frame: CGRect = spot.convert(spot.bounds, to: nil)
        let finger = Finger(at: began, point ?? CGPoint(x: frame.midX, y: frame.midY))
        reader.touchesBegan([finger], with: UIEvent())
        during()
        reader.touchesEnded([finger], with: UIEvent())
        _ = button.accessibilityActivate()
        reader.reset()
    }
}

extension CGRect {
    /// The points `by` inside the middle of each edge, or outside it where
    /// `by` is less than nought.
    func atEdges(_ by: CGFloat) -> [CGPoint] {
        [CGPoint(x: midX, y: minY + by), CGPoint(x: midX, y: maxY - by), CGPoint(x: minX + by, y: midY), CGPoint(x: maxX - by, y: midY)]
    }
}

/// The seconds awake, as a test sets them.
final class TestUptime: @unchecked Sendable {
    private let lock = NSLock()
    private var moment: TimeInterval = 1_000

    var now: TimeInterval { lock.withLock { moment } }
    var clock: TouchClock { TouchClock { [self] in now } }

    func advance(_ seconds: TimeInterval) { lock.withLock { moment += seconds } }

    func terms(isActive: Bool = true) -> TouchTerms { TouchTerms(clock: clock, isActive: isActive) }
}
