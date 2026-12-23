// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit

/// Defaults of a test's own that leave nothing behind (#286): a real
/// persistent domain, whose name is a path, so its file lies in a temporary
/// folder of its own and not in ~/Library/Preferences. Removing a domain
/// empties its file and keeps it, and the preferences daemon writes a
/// deleted one again; a folder removed with its file stays gone.
///
/// Everything else is as for any suite: the values are the domain's own
/// (`persistentDomain(forName: suite)`), the search list is searched after
/// it, and another instance over it (`UserDefaults(over:)`) reads them.
///
/// End it with `defer { defaults.discard() }`. Where it outlives the
/// function that makes it (the caller's model holds it), it goes with the
/// run's folder when the test process ends, and so does whatever is written
/// after `discard()`: the daemon makes the folder again for that.
final class ScratchDefaults: UserDefaults {
    /// Holds the folder of every one this process makes.
    static let runFolder: URL = {
        atexit { try? FileManager.default.removeItem(at: ScratchDefaults.runFolder) }
        return FileManager.default.temporaryDirectory.appendingPathComponent("napcat-defaults-\(UUID().uuidString)")
    }()

    /// The folder that holds the domain's one file.
    let folder: URL
    /// The domain's name, for `persistentDomain(forName:)` and for code that
    /// is handed the name of the app's own domain.
    let suite: String

    init() {
        folder = Self.runFolder.appendingPathComponent(UUID().uuidString)
        suite = folder.appendingPathComponent("suite").path
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        super.init(suiteName: suite)!
    }

    /// Empties the domain, then removes its folder and the file in it.
    func discard() {
        removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}

extension UserDefaults {
    /// Another instance over `scratch`'s domain, as a relaunch opens it.
    convenience init(over scratch: ScratchDefaults) {
        self.init(suiteName: scratch.suite)!
    }
}
