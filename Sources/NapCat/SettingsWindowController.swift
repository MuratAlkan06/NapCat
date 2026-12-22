import AppKit
import SwiftUI

/// The pane the Settings window shows, and the most height it may take. Its
/// own small observable, so a pane switch re-renders the window content
/// without a model publish.
@MainActor
final class SettingsSelection: ObservableObject {
    @Published var pane: SettingsPane
    /// The content height the window's screen has room for; a taller pane
    /// scrolls. No limit until the window has a screen to measure.
    @Published var maxHeight: CGFloat = .infinity

    init(pane: SettingsPane) {
        self.pane = pane
    }
}

/// The Settings window's AppKit side effects and the one screen fact it
/// reads, injectable so a test can build the window without ever putting it
/// on screen or activating the test runner, for a screen of any size.
@MainActor
struct SettingsWindowHooks {
    /// Runs BEFORE the window is ordered front: an LSUIElement app is not
    /// active when the user reaches for it, and a window ordered front by an
    /// inactive app opens behind the frontmost app's windows.
    var activate: () -> Void
    var present: (NSWindow) -> Void
    /// Runs as the window closes: hand focus back to the app the user came
    /// from, instead of leaving NapCat active with no window at all.
    var afterClose: () -> Void
    /// S-PAIR-C1 (#168): attach the managed sheet to the window, and take
    /// it off again.
    var beginSheet: (_ window: NSWindow, _ sheet: NSWindow) -> Void = { $0.beginSheet($1) }
    var endSheet: (_ window: NSWindow, _ sheet: NSWindow) -> Void = { $0.endSheet($1) }
    /// The part of the window's screen the menu bar and the Dock leave free;
    /// nil without a screen.
    var visibleFrame: (_ window: NSWindow) -> NSRect? = { ($0.screen ?? NSScreen.main)?.visibleFrame }

    static var live: SettingsWindowHooks {
        SettingsWindowHooks(
            activate: { NSApp.activate() },
            present: { $0.makeKeyAndOrderFront(nil) },
            afterClose: { NSApp.hide(nil) }
        )
    }
}

/// The Settings window (Panel 2.0 slice W, issue #78): a managed NSWindow —
/// NapCat runs on a plain NSApplication + AppDelegate with no SwiftUI `App`,
/// and a SwiftUI `Settings` scene (with `openSettings`) exists only inside
/// one. Preference-style toolbar tabs (`SettingsPane`), the title is the
/// active pane, the content is `SettingsRootView` at a fixed width, and the
/// last pane is restored from `DefaultsKey.settingsSelectedPane`.
///
/// Activation (LSUIElement): the app stays `.accessory` throughout — it is
/// never promoted to a regular app for the window's sake, so it never gains a
/// Dock tile or an app-switcher entry to leave behind. `show()` activates
/// first, then orders the window front; closing hands focus back
/// (`SettingsWindowHooks`). The window is not miniaturizable (an accessory
/// app's minimised window would be a Dock tile with no app behind it) and not
/// resizable (the width is fixed; the height follows the pane, up to what the
/// screen has room for — `fitToScreen`).
///
/// Built lazily on the first `show()` and kept for reuse — closing only
/// orders it out. Every time it becomes key, `onBecameKey` runs the owner's
/// reconciliation (MenuContentView mirrors its menu-open refresh), so the
/// panes always render freshly observed state.
///
/// The managed sheet (S-PAIR-C1, #168): at most ONE sheet, attached to this
/// window (the pairing ceremony's). The window reports whether the sheet is
/// key and unoccluded (`onSheetVisible`), and closing the window is the
/// sheet's Cancel (`onWillClose`).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    private let model: MenuStateModel
    private let defaults: UserDefaults
    private let hooks: SettingsWindowHooks
    let selection: SettingsSelection
    /// The owner's refresh, run every time the window becomes key.
    var onBecameKey: (() -> Void)?
    /// The window is closing (S-PAIR-C1: a ceremony's sheet cancels).
    var onWillClose: (() -> Void)?
    /// The managed sheet became key and unoccluded (true), or stopped
    /// being so (false).
    var onSheetVisible: ((Bool) -> Void)?
    private(set) var window: NSWindow?
    /// The managed sheet, while one is attached.
    private(set) var sheet: NSWindow?
    private var sheetObservers: [NSObjectProtocol] = []

    init(model: MenuStateModel, defaults: UserDefaults, hooks: SettingsWindowHooks = .live) {
        self.model = model
        self.defaults = defaults
        self.hooks = hooks
        selection = SettingsSelection(pane: SettingsPane.restored(
            stored: defaults.object(forKey: DefaultsKey.settingsSelectedPane),
            available: model.settingsPanes))
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Opens the window — or brings it back — on the current pane:
    /// activation first, then the window.
    func show() {
        let window = self.window ?? makeWindow()
        fitToScreen()
        hooks.activate()
        hooks.present(window)
    }

    /// A toolbar click: show the pane, title the window after it, and store
    /// it for the next launch. Panes this wiring does not show are ignored.
    func select(_ pane: SettingsPane) {
        guard model.settingsPanes.contains(pane) else { return }
        selection.pane = pane
        defaults.set(pane.rawValue, forKey: DefaultsKey.settingsSelectedPane)
        applyTitle()
        window?.toolbar?.selectedItemIdentifier = Self.toolbarIdentifier(pane)
    }

    /// Attaches `content` as the window's one sheet (opening the window
    /// first if needed). A second request while one is attached is ignored.
    func presentSheet(_ content: some View) {
        guard sheet == nil else { return }
        let window = self.window ?? makeWindow()
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: content))
        sheet.styleMask = [.titled]
        sheet.isReleasedWhenClosed = false
        sheet.animationBehavior = .none
        self.sheet = sheet
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeOcclusionStateNotification] {
            sheetObservers.append(center.addObserver(forName: name, object: sheet, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportSheetVisibility() }
            })
        }
        hooks.beginSheet(window, sheet)
    }

    /// Takes the sheet off, if one is attached.
    func dismissSheet() {
        guard let sheet else { return }
        for observer in sheetObservers { NotificationCenter.default.removeObserver(observer) }
        sheetObservers = []
        self.sheet = nil
        if let window { hooks.endSheet(window, sheet) }
    }

    private func reportSheetVisibility() {
        guard let sheet else { return }
        onSheetVisible?(sheet.isKeyWindow && sheet.occlusionState.contains(.visible))
    }

    static func toolbarIdentifier(_ pane: SettingsPane) -> NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("settings.\(pane.rawValue)")
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsRootView(model: model, selection: selection))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsMetrics.width, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.delegate = self
        // The hosting view's constraints hold the window to the content's
        // fitting size (fixed width, the pane's height).
        window.contentViewController = hosting

        let toolbar = NSToolbar(identifier: "com.muratalkan.napcat.settings")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbarStyle = .preference
        window.toolbar = toolbar
        toolbar.selectedItemIdentifier = Self.toolbarIdentifier(selection.pane)

        self.window = window
        applyTitle()
        window.center()
        // Laid out once before the screen's limit is set, and again under
        // it: a limit set before the first layout would leave the window at
        // the height it had without one.
        window.layoutIfNeeded()
        fitToScreen()
        window.layoutIfNeeded()
        // SwiftUI applies a changed limit on a turn of its own choosing. A
        // window still over it takes its content anew before it is shown: a
        // new hosting view reads the limit as it is first laid out.
        if window.contentLayoutRect.height > selection.maxHeight {
            window.contentViewController = NSHostingController(rootView: hosting.rootView)
            applyTitle()
            window.layoutIfNeeded()
            // The pane's height is final only once it has been laid out; the
            // window takes it as its constraints are updated again.
            window.contentView?.needsUpdateConstraints = true
            window.layoutIfNeeded()
        }
        return window
    }

    /// Holds the window to its screen: the pane may take what the visible
    /// frame leaves under the title bar and the toolbar (a taller one
    /// scrolls), and a window reaching above or below the visible frame
    /// moves whole into it. Not `moving` while the window changes screen:
    /// that is the owner's drag.
    private func fitToScreen(moving: Bool = true) {
        guard let window else { return }
        guard let visible = hooks.visibleFrame(window) else {
            selection.maxHeight = .infinity
            return
        }
        let bars = window.frame.height - window.contentLayoutRect.height
        let limit = max(0, (visible.height - bars).rounded(.down))
        if selection.maxHeight != limit { selection.maxHeight = limit }
        guard moving else { return }
        let y = min(max(window.frame.minY, visible.minY), visible.maxY - window.frame.height)
        if window.frame.minY != y { window.setFrameOrigin(NSPoint(x: window.frame.minX, y: y)) }
    }

    @objc private func screensChanged(_ notification: Notification) {
        fitToScreen()
    }

    private func applyTitle() {
        let title = selection.pane.title
        window?.contentViewController?.title = title
        window?.title = title
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        onBecameKey?()
    }

    func windowDidResize(_ notification: Notification) {
        fitToScreen()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        fitToScreen(moving: false)
    }

    func windowWillClose(_ notification: Notification) {
        onWillClose?()
        hooks.afterClose()
    }

    // MARK: NSToolbarDelegate

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = SettingsPane.allCases.first(where: { Self.toolbarIdentifier($0) == itemIdentifier }) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(toolbarItemSelected(_:))
        return item
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        model.settingsPanes.map(Self.toolbarIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        model.settingsPanes.map(Self.toolbarIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        model.settingsPanes.map(Self.toolbarIdentifier)
    }

    @objc private func toolbarItemSelected(_ sender: NSToolbarItem) {
        guard let pane = SettingsPane.allCases.first(where: { Self.toolbarIdentifier($0) == sender.itemIdentifier }) else {
            return
        }
        select(pane)
    }
}

/// NapCat's main menu. An LSUIElement app never shows a menu bar, but while
/// it is active (the Settings window is key, a NapCat alert is up) AppKit
/// still matches key equivalents against `NSApp.mainMenu` — so this is where
/// ⌘, opens Settings from anywhere outside the status menu (the open status
/// menu carries its own hidden ⌘, item, see MenuContentView), and where the
/// Settings window gets ⌘W and ⌘Q.
enum AppMainMenu {
    @MainActor
    static func make(settingsTarget: MenuContentView) -> NSMenu {
        let appMenu = NSMenu(title: "NapCat")
        let settings = NSMenuItem(title: "Settings…", action: #selector(MenuContentView.showSettings(_:)),
                                  keyEquivalent: ",")
        settings.keyEquivalentModifierMask = .command
        settings.target = settingsTarget
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit NapCat", action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))

        let main = NSMenu(title: "Main")
        for submenu in [appMenu, windowMenu] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }
}
