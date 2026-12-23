import AppKit
import Combine
import os

/// Creates and owns the NSStatusItem and its menu, and drives the animated
/// pixel-art cat icon through AnimationEngine (P4). If the frame PNGs are
/// missing from the bundle, the P1 placeholder icon stays and no animation
/// runs — the app remains fully functional.
@MainActor
final class StatusItemController {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "statusitem")

    /// Menu bar icon render height in points (18 → 21 per user request,
    /// 2026-07-10). Applies to loaded frame images and the placeholder. The
    /// idle frames are rendered 1:1 at 21px (the hand-drawn groom→sit cycle,
    /// 2026-11-19); run/sit remain 18px on-grid art upscaled to 21pt until
    /// their replacements are drawn.
    static let iconPointHeight: CGFloat = 21

    private let statusItem: NSStatusItem
    private let menuContent: MenuContentView
    /// nil when the bundle lacks Resources/frames (placeholder fallback).
    private(set) var animationEngine: AnimationEngine?
    private var cancellables: Set<AnyCancellable> = []

    init(menuContent: MenuContentView) {
        self.menuContent = menuContent
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Self.placeholderIcon()
        if let button = statusItem.button { Self.nameButton(button) }
        statusItem.menu = menuContent.menu

        guard
            let framesDirectory = Bundle.main.resourceURL?
                .appendingPathComponent("frames", isDirectory: true),
            let frames = Self.loadFrameImages(from: framesDirectory)
        else {
            Self.logger.error("frame PNGs missing from bundle Resources/frames — keeping the static placeholder icon")
            return
        }

        let strip = FrameStripView(button: statusItem.button, frames: frames)
        let engine = AnimationEngine()
        animationEngine = engine
        engine.onFrame = { set, index in strip.show(set, index) }
        engine.start()

        // The icon renders from the SAME observed state the menu shows
        // (MenuStateModel's published mirrors, ADR §6): observed pmset state
        // drives run, ChargeLimiter featureState == .paused drives sit
        // (locked mapping, 2026-07-09). Unknown observed state (nil) is
        // never guessed as active.
        menuContent.model.$stayAwakeObserved
            .combineLatest(menuContent.model.$featureState)
            .sink { [weak engine] observed, feature in
                MainActor.assumeIsolated {
                    engine?.setAppState(
                        stayAwakeOn: observed == true,
                        chargePaused: feature == .paused
                    )
                }
            }
            .store(in: &cancellables)
    }

    /// The status item's name for VoiceOver.
    static let statusItemName = "NapCat"

    /// UI audit M1b (2026-11-19): the button shows only the cat image, so
    /// VoiceOver had no name to read. Applied once at creation — before the
    /// frames load, so the placeholder fallback is named too — and kept
    /// across every animation frame. The button shows no hover
    /// tooltip (issue #375): the name is its VoiceOver label only.
    /// Internal so tests can apply it to a plain NSButton (a test must never
    /// add an item to the real menu bar).
    static func nameButton(_ button: NSButton) {
        button.setAccessibilityLabel(statusItemName)
    }

    /// Loads every animation frame from a frames directory as an
    /// iconPointHeight-tall template image with @1x and @2x bitmap
    /// representations. ANY missing or undecodable file fails the whole load
    /// (nil → caller keeps the placeholder icon). Internal so tests can point
    /// it at the repo's Resources/frames.
    static func loadFrameImages(from directory: URL) -> [FrameSet: [NSImage]]? {
        var result: [FrameSet: [NSImage]] = [:]
        for set in FrameSet.allCases {
            var images: [NSImage] = []
            for name in set.frameNames {
                guard
                    let data1x = try? Data(contentsOf: directory.appendingPathComponent("\(name).png")),
                    let rep1x = NSBitmapImageRep(data: data1x),
                    rep1x.pixelsHigh > 0,
                    let data2x = try? Data(contentsOf: directory.appendingPathComponent("\(name)@2x.png")),
                    let rep2x = NSBitmapImageRep(data: data2x)
                else { return nil }
                // Height renders at iconPointHeight; width follows the
                // frame's pixel aspect ratio so non-square frames scale
                // proportionally (all current frames are square — run/sit 18px,
                // idle 21px → 21×21pt). Both backings cover the same point
                // rect → 1x+2x.
                let pointSize = NSSize(
                    width: Self.iconPointHeight * CGFloat(rep1x.pixelsWide) / CGFloat(rep1x.pixelsHigh),
                    height: Self.iconPointHeight
                )
                rep1x.size = pointSize
                rep2x.size = pointSize
                let image = NSImage(size: pointSize)
                image.addRepresentation(rep1x)
                image.addRepresentation(rep2x)
                // Black + alpha template: the system tints it for the
                // menu bar in light/dark/selected states.
                image.isTemplate = true
                images.append(image)
            }
            result[set] = images
        }
        return result
    }

    /// Simple cat-ish silhouette (head + two ears) drawn in code at
    /// iconPointHeight (square). Template image (black + alpha) so the system
    /// tints it for the menu bar. Kept as the fallback icon when the frame
    /// assets cannot be loaded. Internal (not private) so tests can inspect it.
    static func placeholderIcon() -> NSImage {
        let size = NSSize(width: iconPointHeight, height: iconPointHeight)
        let image = NSImage(size: size, flipped: false) { rect in
            // Paths are authored in the original 18×18 design space; scale
            // the context so the silhouette fills the current icon size.
            let transform = NSAffineTransform()
            transform.scale(by: rect.height / 18)
            transform.concat()

            let head = NSBezierPath(ovalIn: NSRect(x: 3, y: 2, width: 12, height: 11))

            let leftEar = NSBezierPath()
            leftEar.move(to: NSPoint(x: 4, y: 9))
            leftEar.line(to: NSPoint(x: 5, y: 16))
            leftEar.line(to: NSPoint(x: 9, y: 12))
            leftEar.close()

            let rightEar = NSBezierPath()
            rightEar.move(to: NSPoint(x: 14, y: 9))
            rightEar.line(to: NSPoint(x: 13, y: 16))
            rightEar.line(to: NSPoint(x: 9, y: 12))
            rightEar.close()

            NSColor.black.setFill()
            head.fill()
            leftEar.fill()
            rightEar.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The animated cat inside the status item's button.
///
/// The frames of a set lie side by side in ONE template image, the strip,
/// which the system tints like any menu bar image. This view is a window the
/// size of the button onto that strip, and a new frame only moves the strip's
/// layer under it. No view is displayed again for a frame: AppKit answers
/// every redisplay inside a status item by drawing its copies of the item
/// again, the ones it keeps for menu bars other than the active one, and that
/// was most of what a frame cost (issue #117).
///
/// A further display has a menu bar of its own, which may show one of those
/// copies. So while more than one display is attached, the button gets each
/// frame as its own image and AppKit draws the copies again: the cat moves in
/// every menu bar.
@MainActor
final class FrameStripView: NSView {
    /// One frame's size in the menu bar; every frame is square.
    static let frameSize = NSSize(width: StatusItemController.iconPointHeight,
                                  height: StatusItemController.iconPointHeight)

    private let frames: [FrameSet: [NSImage]]
    /// Drawn when a set is first shown, for the button's size at that time.
    private var strips: [FrameSet: NSImage] = [:]
    private let displayCount: @MainActor () -> Int
    private let stripView = NSImageView()
    private weak var button: NSButton?
    /// The button's own image while the strip shows the cat: nothing, in a
    /// frame's size, so the system gives the item the width it gives a frame,
    /// and that width never changes.
    private let emptyFrame = NSImage(size: FrameStripView.frameSize, flipped: false) { _ in true }

    /// `displayCount` is a parameter so tests can play a second display.
    init(button: NSButton?, frames: [FrameSet: [NSImage]],
         displayCount: @escaping @MainActor () -> Int = { NSScreen.screens.count }) {
        self.button = button
        self.frames = frames
        self.displayCount = displayCount
        super.init(frame: .zero)
        emptyFrame.isTemplate = true
        autoresizingMask = [.width, .height]
        wantsLayer = true
        clipsToBounds = true
        stripView.imageScaling = .scaleNone
        // The button carries the name; the picture is no element of its own.
        stripView.cell?.setAccessibilityElement(false)
        addSubview(stripView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows one asset of a set (the index is into `FrameSet.frameNames`).
    func show(_ set: FrameSet, _ index: Int) {
        guard let button, let images = frames[set], images.indices.contains(index) else { return }
        if displayCount() > 1 {
            removeFromSuperview()
            button.image = images[index]
            return
        }
        if superview == nil {
            button.image = emptyFrame
            frame = button.bounds
            button.addSubview(self)
        }
        let strip = strips[set] ?? Self.strip(of: images, in: button)
        strips[set] = strip
        if stripView.image !== strip {
            stripView.image = strip
            stripView.frame = NSRect(origin: .zero, size: strip.size)
        }
        // The layer's transform, not a view's frame or bounds: AppKit takes
        // those for a redisplay and draws the copies again. It moves at once:
        // a view's own layer does not animate a change by itself.
        layer?.sublayerTransform = CATransform3DMakeTranslation(-CGFloat(index) * bounds.width, 0, 0)
    }

    /// The button has another size: the next frame draws its strip for it.
    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { strips = [:] }
        super.setFrameSize(newSize)
    }

    /// Clicks belong to the button.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// A set's frames side by side, frame 0 on the left, as one template
    /// image. Each has the whole button's size, with the cat where the button
    /// draws its own image: in the cell's image rectangle, moved to whole
    /// pixels of the screen it is drawn for.
    private static func strip(of frames: [NSImage], in button: NSButton) -> NSImage {
        let cell = button.bounds.size
        let place = button.cell?.imageRect(forBounds: button.bounds) ?? button.bounds
        let size = NSSize(width: cell.width * CGFloat(frames.count), height: cell.height)
        let image = NSImage(size: size, flipped: button.isFlipped) { _ in
            let onePoint = CGSize(width: 1, height: 1)
            let scale = NSGraphicsContext.current?.cgContext.convertToDeviceSpace(onePoint).width ?? 1
            let x = (place.minX * scale).rounded() / scale, y = (place.minY * scale).rounded() / scale
            for (index, frame) in frames.enumerated() {
                let origin = NSPoint(x: CGFloat(index) * cell.width + x, y: y)
                frame.draw(in: NSRect(origin: origin, size: place.size), from: .zero,
                           operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
