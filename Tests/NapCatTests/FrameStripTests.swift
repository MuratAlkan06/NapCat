import AppKit
import Testing
@testable import NapCat

// NOTE: import AppKit (re-exports Foundation), never Foundation directly —
// the CLT toolchain lacks the _Testing_Foundation overlay.

/// The animated icon inside the status item's button (issue #117): what a
/// frame shows, what it leaves alone, and what a further display changes.
/// Everything is drawn offscreen in a plain button: a test never adds an item
/// to the real menu bar, and no timer runs.
@MainActor
struct FrameStripTests {
    /// Counts what makes AppKit draw the item's copies again: a view of the
    /// button that asks to be displayed.
    private final class DisplayCountingButton: NSButton {
        var askedToDisplay = 0
        override var needsDisplay: Bool {
            get { super.needsDisplay }
            set { if newValue { askedToDisplay += 1 }; super.needsDisplay = newValue }
        }
        override func setNeedsDisplay(_ rect: NSRect) {
            askedToDisplay += 1
            super.setNeedsDisplay(rect)
        }
    }

    private static let look: NSAppearance.Name = .vibrantLight
    private static let frames: [FrameSet: [NSImage]]? = StatusItemController.loadFrameImages(
        from: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/frames", isDirectory: true)
    )

    /// A button of the size the menu bar gives the icon.
    private static func makeButton(height: CGFloat = 22) -> DisplayCountingButton {
        let button = DisplayCountingButton(frame: NSRect(x: 0, y: 0, width: 37, height: height))
        button.isBordered = false
        button.title = ""
        button.imagePosition = .imageOnly
        button.wantsLayer = true
        button.appearance = NSAppearance(named: look)
        button.image = StatusItemController.placeholderIcon()
        StatusItemController.nameButton(button)
        return button
    }

    private static func makeStrip(displays: Int = 1) throws -> (DisplayCountingButton, FrameStripView) {
        let loaded = try #require(frames, "Resources/frames did not load")
        let button = makeButton()
        return (button, FrameStripView(button: button, frames: loaded, displayCount: { displays }))
    }

    /// A window that is never shown and says how many pixels its screen has
    /// per point, so a picture does not depend on the screen of the Mac that
    /// runs the test.
    private final class ScaledWindow: NSWindow {
        var scale: CGFloat = 1
        override var backingScaleFactor: CGFloat { scale }
    }

    /// One window with one pixel per point and one with two, for every test
    /// of the suite and never let go.
    private static let windows: [ScaledWindow] = [CGFloat(1), 2].map { scale in
        let window = ScaledWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 60),
                                  styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.scale = scale
        return window
    }

    /// A view, most often the button, as AppKit draws it in one of the two
    /// windows: each pixel's ink (how opaque it is) and its lightness.
    private struct Pixels {
        var ink: [Int] = []
        var light: [Int] = []
    }

    /// The view in both windows, one pixel per point first.
    private typealias Picture = [Pixels]

    private static func picture(of view: NSView) throws -> Picture {
        try windows.map { try pixels(of: view, in: $0) }
    }

    private static func pixels(of view: NSView, in window: ScaledWindow) throws -> Pixels {
        window.contentView?.addSubview(view)
        defer { view.removeFromSuperview() }
        view.layoutSubtreeIfNeeded()
        let rep = try bitmap(view.bounds.size, scale: window.scale)
        view.cacheDisplay(in: view.bounds, to: rep)
        let data = try #require(rep.bitmapData)
        var pixels = Pixels()
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let pixel: Int = y * rep.bytesPerRow + x * 4
                pixels.ink.append(Int(data[pixel + 3]))
                pixels.light.append(Int(data[pixel]))
            }
        }
        return pixels
    }

    private static func bitmap(_ size: NSSize, scale: CGFloat) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = size
        return rep
    }

    /// What the strip is held against: a frame as the button's own image.
    ///
    /// Before macOS 27 a button does not follow the scale its window states:
    /// on a Mac whose screen has one pixel per point it puts a frame on whole
    /// points and may take the art made for that scale. So with two pixels per
    /// point the button gets the frame inside an image of its own size, which
    /// leaves it nothing to place and nothing to choose. With a further
    /// display no strip shows: both buttons draw the frame by themselves.
    private static func ownPicture(of frame: NSImage, in button: NSButton, displays: Int = 1) throws -> Picture {
        button.image = frame
        guard displays == 1 else { return try picture(of: button) }
        let whole = try buttonSized(frame, in: button)
        let onePixel = try pixels(of: button, in: windows[0])
        button.image = whole
        return [onePixel, try pixels(of: button, in: windows[1])]
    }

    /// An image as big as the button: the frame's finest art, drawn with two
    /// pixels per point where the button's cell puts the frame.
    private static func buttonSized(_ frame: NSImage, in button: NSButton) throws -> NSImage {
        let size: NSSize = button.bounds.size
        let art = try #require(frame.representations.max { $0.pixelsWide < $1.pixelsWide })
        var place: NSRect = try #require(button.cell).imageRect(forBounds: button.bounds)
        if button.isFlipped { place.origin.y = size.height - place.maxY }
        let rep = try bitmap(size, scale: 2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        #expect(art.draw(in: place))
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    /// The largest difference between two pictures, of 255, in each window.
    private static func differences(_ a: Picture, _ b: Picture, in part: KeyPath<Pixels, [Int]>) -> [Int] {
        zip(a, b).map { one, other in
            zip(one[keyPath: part], other[keyPath: part]).map { abs($0 - $1) }.max() ?? 0
        }
    }

    /// Whether two pictures show the same cat in the same place. With one
    /// pixel per point the art is scaled to a size that does not fit its own
    /// pixels, so its edges may differ a little more there (measured: 14; the
    /// nearest other frame of a set: 42).
    private static func alike(_ a: Picture, _ b: Picture, in part: KeyPath<Pixels, [Int]> = \.ink) -> Bool {
        let found: [Int] = differences(a, b, in: part)
        return found.count == 2 && found[0] <= 24 && found[1] <= 8
    }

    /// Whether a cat shows in both windows.
    private static func showsACat(_ picture: Picture) -> Bool {
        picture.count == 2 && picture.allSatisfy { ($0.ink.max() ?? 0) > 128 }
    }

    private static func controllerCode() throws -> String {
        LidGuardStructureTests.codeOnly(try String(
            contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent("StatusItemController.swift"),
            encoding: .utf8
        ))
    }

    // MARK: - What a frame shows

    /// Every frame of every set, in playing order, looks as it does when the
    /// button draws that frame's own image: same picture, same place, same
    /// tint. The other frames of the set differ, so a wrong frame would show.
    @Test(arguments: FrameSet.allCases)
    func everyFrameLooksLikeTheButtonsOwnImage(set: FrameSet) throws {
        let (button, strip) = try Self.makeStrip()
        let reference = Self.makeButton()
        let images = try #require(Self.frames?[set])
        for index in set.playbackSequence {
            strip.show(set, index)
            let shown = try Self.picture(of: button)
            let wanted = try Self.ownPicture(of: images[index], in: reference)
            #expect(Self.showsACat(wanted), "\(set)\(index): vacuity: the reference shows a cat")
            #expect(Self.alike(shown, wanted), "\(set)\(index): \(Self.differences(shown, wanted, in: \.ink))")
            let other: Int = (index + 1) % set.frameCount
            let wrong = try Self.ownPicture(of: images[other], in: reference)
            #expect(!Self.alike(shown, wrong), "\(set)\(index) cannot be told from frame \(other)")
        }
    }

    /// The picture the strip is held against is the button's own: also with
    /// two pixels per point, where the button gets it in an image of its own
    /// size. Checked where a button follows the scale its window states.
    @Test(.enabled(if: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27),
          arguments: FrameSet.allCases)
    func theReferenceIsTheButtonsOwnPicture(set: FrameSet) throws {
        let button = Self.makeButton(), reference = Self.makeButton()
        for (index, image) in try #require(Self.frames?[set]).enumerated() {
            button.image = image
            let own = try Self.picture(of: button), wanted = try Self.ownPicture(of: image, in: reference)
            #expect(Self.showsACat(own), "\(set)\(index): vacuity: the button shows a cat")
            #expect(Self.alike(own, wanted), "\(set)\(index): \(Self.differences(own, wanted, in: \.ink))")
            #expect(Self.alike(own, wanted, in: \.light), "\(set)\(index): not the system's tint")
        }
    }

    /// The engine's frames reach the button: run while awake, still on the
    /// same frame while the screens sleep, from frame 0 again on wake.
    @Test func theEnginesFramesReachTheButton() throws {
        let (button, strip) = try Self.makeStrip()
        let reference = Self.makeButton()
        let run = try #require(Self.frames?[.run]), idle = try #require(Self.frames?[.idle])
        func shows(_ image: NSImage) throws -> Bool {
            Self.alike(try Self.picture(of: button), try Self.ownPicture(of: image, in: reference))
        }
        let engine = AnimationEngine(schedulesTimers: false)
        engine.onFrame = { set, index in strip.show(set, index) }
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        #expect(try shows(run[0]))
        engine.tick()
        engine.tick()
        #expect(try shows(run[2]))
        engine.handleScreensDidSleep()
        engine.tick()
        #expect(try shows(run[2]))
        #expect(engine.tickCount == 2)
        engine.handleScreensDidWake()
        #expect(try shows(run[0]))
        engine.setAppState(stayAwakeOn: false, chargePaused: false)
        #expect(try shows(idle[0]))
    }

    /// The set's other frames lie left and right of the one that shows. None
    /// of them shows beside the button, where the menu bar's other items are.
    @Test(arguments: FrameSet.allCases)
    func noOtherFrameShowsBesideTheButton(set: FrameSet) throws {
        let (button, strip) = try Self.makeStrip()
        let size: NSSize = button.frame.size
        let row = NSView(frame: NSRect(x: 0, y: 0, width: size.width * 3, height: size.height))
        row.wantsLayer = true
        button.setFrameOrigin(NSPoint(x: size.width, y: 0))
        row.addSubview(button)
        for index in set.playbackSequence {
            strip.show(set, index)
            for (scale, pixels) in zip([1, 2], try Self.picture(of: row)) {
                let third: Int = Int(size.width) * scale
                var strongest: [Int] = [0, 0, 0]
                for (offset, ink) in pixels.ink.enumerated() {
                    let place: Int = (offset % (third * 3)) / third
                    strongest[place] = max(strongest[place], ink)
                }
                #expect(strongest[1] > 128, "\(set)\(index): vacuity: the cat shows in the button")
                #expect(strongest[0] == 0 && strongest[2] == 0, "\(set)\(index) at \(scale)x: \(strongest)")
            }
        }
    }

    // MARK: - What a frame leaves alone

    /// The cost lock: a further frame of the same set does not ask the button
    /// to display itself, swaps no image and moves no view, so AppKit has
    /// nothing to draw again. Only the strip's layer moves.
    @Test(arguments: FrameSet.allCases)
    func aFrameDisplaysNoViewAgain(set: FrameSet) throws {
        let (button, strip) = try Self.makeStrip()
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func images(_ views: [NSView]) -> [NSImage?] { views.map { ($0 as? NSImageView)?.image } }
        strip.show(set, 0)
        button.layoutSubtreeIfNeeded()
        let before: [NSView] = views(button)
        let frames: [NSRect] = before.map(\.frame), bounds: [NSRect] = before.map(\.bounds)
        let buttonImage: NSImage? = button.image, viewImages: [NSImage?] = images(before)
        #expect(viewImages.contains { $0 != nil }, "vacuity: the strip shows an image")
        button.askedToDisplay = 0
        for index in set.playbackSequence {
            strip.show(set, index)
            #expect(views(button) == before)
            #expect(before.map(\.frame) == frames, "\(set)\(index)")
            #expect(before.map(\.bounds) == bounds, "\(set)\(index)")
        }
        #expect(button.askedToDisplay == 0)
        #expect(button.image === buttonImage)
        #expect(zip(images(before), viewImages).allSatisfy { $0 === $1 })

        // And no line of the file asks a view to display itself by name.
        let source = try Self.controllerCode()
        for word in ["eedsDisplay", "isplayIfNeeded", ".display(", "eedsLayout"] {
            #expect(!source.contains(word), "\(word)")
        }
    }

    /// A frame replaces the one before it at once, never by sliding along the
    /// strip: the view answers "no animation" for its layer. (Vacuity: inside
    /// a group that allows implicit animations it does not.)
    @Test func aFrameNeverSlidesIn() throws {
        let (_, strip) = try Self.makeStrip()
        strip.show(.run, 0)
        strip.show(.run, 1)
        let layer = try #require(strip.layer)
        func refusesToAnimate() -> Bool {
            layer.delegate?.action?(for: layer, forKey: "sublayerTransform") is NSNull
        }
        #expect(refusesToAnimate())
        #expect(layer.animationKeys() == nil)
        NSAnimationContext.runAnimationGroup { context in
            context.allowsImplicitAnimation = true
            #expect(!refusesToAnimate())
        }

        // And no line of the file opens such a group or animates by name.
        let source = try Self.controllerCode()
        for word in ["NSAnimationContext", "animator()", "BasicAnimation", "CATransition"] {
            #expect(!source.contains(word), "\(word)")
        }
    }

    /// No jump in width: with the empty image the button asks for exactly the
    /// size it asks for with a frame's image or the placeholder, whatever set
    /// and frame shows and however many displays there are.
    @Test(arguments: [1, 2])
    func theButtonsSizeNeverChanges(displays: Int) throws {
        let (button, strip) = try Self.makeStrip(displays: displays)
        let reference = Self.makeButton()
        let placeholder: NSSize = reference.intrinsicContentSize
        reference.image = try #require(Self.frames?[.run]?.first)
        let wanted: NSSize = reference.intrinsicContentSize
        #expect(wanted == placeholder)
        for set in FrameSet.allCases {
            for index in set.playbackSequence {
                strip.show(set, index)
                #expect(button.intrinsicContentSize == wanted, "\(set)\(index)")
                #expect(button.fittingSize == reference.fittingSize, "\(set)\(index)")
            }
        }
        let side: CGFloat = StatusItemController.iconPointHeight
        #expect(FrameStripView.frameSize == NSSize(width: side, height: side))
    }

    /// The cat stays where the button puts its own image when the menu bar
    /// gets another height: the next frame is drawn for the new size, and
    /// again for the old one.
    @Test func aFrameFollowsTheButtonsHeight() throws {
        let (button, strip) = try Self.makeStrip()
        let run = try #require(Self.frames?[.run])
        strip.show(.run, 0)
        for (index, height) in [(1, CGFloat(33)), (2, 24), (3, 22)] {
            button.setFrameSize(NSSize(width: button.frame.width, height: height))
            strip.show(.run, index)
            #expect(strip.frame == button.bounds)
            let reference = Self.makeButton(height: height)
            let shown = try Self.picture(of: button), wanted = try Self.ownPicture(of: run[index], in: reference)
            #expect(Self.showsACat(wanted), "vacuity: the reference shows a cat")
            #expect(Self.alike(shown, wanted), "\(height) points: \(Self.differences(shown, wanted, in: \.ink))")
        }
    }

    /// The button keeps its name and its clicks; the picture adds neither an
    /// element for VoiceOver nor a tooltip.
    @Test(arguments: [1, 2])
    func theButtonKeepsItsNameAndItsClicks(displays: Int) throws {
        let (button, strip) = try Self.makeStrip(displays: displays)
        let holder = NSView(frame: button.frame)
        holder.addSubview(button)
        for index in 0..<FrameSet.run.frameCount {
            strip.show(.run, index)
            #expect(button.accessibilityLabel() == "NapCat")
            let centre = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
            #expect(holder.hitTest(centre) === button)
        }
        let elements: [Any] = NSAccessibility.unignoredChildren(from: strip.accessibilityChildren() ?? [])
        #expect(elements.isEmpty, "\(elements)")
        #expect(button.accessibilityChildren()?.count == Self.makeButton().accessibilityChildren()?.count)
        func inside(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + inside($0) } }
        #expect(inside(button).contains(strip) == (displays == 1))
        #expect(([button] + inside(button)).allSatisfy { $0.toolTip == nil })
    }

    // MARK: - The system's tint

    /// The system tints the cat, and tints it again when the look of the menu
    /// bar changes while the cat runs — without a new frame, and on the frame
    /// that is showing: always as it tints the button's own image, darker on
    /// a light look than on a dark one.
    @Test(arguments: [1, 2])
    func theTintFollowsTheMenuBar(displays: Int) throws {
        let (button, strip) = try Self.makeStrip(displays: displays)
        let reference = Self.makeButton()
        let frame = try #require(Self.frames?[.run]?[3])
        strip.show(.run, 0)
        strip.show(.run, 3)
        #expect(button.image?.isTemplate == true)
        var brightest: [NSAppearance.Name: Int] = [:]
        let looks: [NSAppearance.Name] = [.vibrantLight, .vibrantDark, .aqua, .darkAqua, .aqua]
        for look in looks {
            button.appearance = NSAppearance(named: look)
            reference.appearance = NSAppearance(named: look)
            let shown = try Self.picture(of: button)
            let wanted = try Self.ownPicture(of: frame, in: reference, displays: displays)
            #expect(Self.alike(shown, wanted), "\(look.rawValue): not frame 3")
            #expect(Self.alike(shown, wanted, in: \.light), "\(look.rawValue): not the system's tint")
            brightest[look] = shown.last?.light.max()
        }
        let onLight: Int = try #require(brightest[.aqua]), onDark: Int = try #require(brightest[.darkAqua])
        #expect(onDark > onLight + 64, "\(onDark) on dark, \(onLight) on light")
    }

    // MARK: - A further display

    /// With a second display attached every frame is the button's own image,
    /// so AppKit draws the copies that display's menu bar shows; back on one
    /// display the strip takes over again, on the right frame.
    @Test func aFurtherDisplayGetsEveryFrameToo() throws {
        let images = try #require(Self.frames)
        let run = try #require(images[.run])
        var displays = 1
        let button = Self.makeButton(), reference = Self.makeButton()
        let strip = FrameStripView(button: button, frames: images, displayCount: { displays })
        func shows(_ image: NSImage) throws -> Bool {
            let wanted = try Self.ownPicture(of: image, in: reference, displays: displays)
            return Self.alike(try Self.picture(of: button), wanted)
        }
        strip.show(.run, 0)
        #expect(!run.contains { $0 === button.image })
        #expect(try shows(run[0]))

        displays = 2
        for index in 1..<run.count {
            button.askedToDisplay = 0
            strip.show(.run, index)
            #expect(button.image === run[index])
            #expect(button.askedToDisplay > 0, "frame \(index): the button must be displayed again")
            #expect(strip.superview == nil, "the strip must not show through")
            #expect(try shows(run[index]))
        }

        displays = 1
        strip.show(.run, 1)
        #expect(!run.contains { $0 === button.image })
        #expect(try shows(run[1]))
    }

    /// An index outside the set changes nothing, and neither does a frame
    /// without a button to show it in.
    @Test func aFrameThatDoesNotExistChangesNothing() throws {
        let (button, strip) = try Self.makeStrip()
        strip.show(.run, 1)
        let before = try Self.picture(of: button)
        strip.show(.run, FrameSet.run.frameCount)
        strip.show(.run, -1)
        #expect(Self.alike(try Self.picture(of: button), before))
        let loose = FrameStripView(button: nil, frames: try #require(Self.frames), displayCount: { 1 })
        loose.show(.run, 1)
        #expect(loose.superview == nil)
    }

    // MARK: - The wiring

    /// The controller keeps the placeholder until the frames have loaded, and
    /// then hands every frame of the engine to the strip.
    @Test func theControllerShowsFramesOnlyThroughTheStrip() throws {
        let source = try Self.controllerCode()
        let start = try #require(source.range(of: "init(menuContent: MenuContentView) {"))
        let end = try #require(source[start.upperBound...].range(of: "\n    }\n"))
        let body = source[start.upperBound..<end.lowerBound]
        let created = try #require(body.range(of: "statusItem(withLength: NSStatusItem.variableLength)"))
        let placeholder = try #require(body.range(of: "statusItem.button?.image = Self.placeholderIcon()"))
        let bail = try #require(body.range(of: "return\n"), "missing frames must leave the placeholder")
        let strip = try #require(body.range(of: "FrameStripView(button: statusItem.button, frames: frames)"))
        let frame = try #require(body.range(of: "engine.onFrame = { set, index in strip.show(set, index) }"))
        let started = try #require(body.range(of: "engine.start()"))
        let order: [String.Index] = [created.lowerBound, placeholder.lowerBound, bail.lowerBound,
                                     strip.lowerBound, frame.lowerBound, started.lowerBound]
        #expect(order == order.sorted())
        #expect(body.components(separatedBy: ".image = ").count == 2, "only the placeholder is set here")
    }
}
