// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit

/// Defaults of a test's own, kept in this process alone (#286): no file, and
/// no preferences daemon between a write and the read that follows it. A
/// value set is the value read, however busy the machine is.
///
/// They answer as a real suite does (`PersistenceTests` asks both the same).
/// A launch argument is read first, then the domain's own value
/// (`persistentDomain(forName: suite)`), then the suites added to the search
/// list, then what was registered. Another instance over the same domain, as
/// a relaunch opens it, is `ScratchDefaults(over:)`.
///
/// One difference, on purpose: launch arguments and registered values are the
/// whole process's in the preferences, and a search list is shared by every
/// instance over its suite. Here all three are the instance's own, so no test
/// reaches another's, and a relaunch starts without them.
///
/// `synchronize()` is the real one, over a real domain of this name that is
/// never written. Whatever a test asks of the preferences system itself needs
/// a real suite (`PersistenceTests`).
///
/// End it with `defer { defaults.discard() }`.
class ScratchDefaults: UserDefaults {
    /// The domain's name, for `persistentDomain(forName:)` and for code that
    /// is handed the name of the app's own domain. It is a path in the
    /// temporary folder, so a real suite opened by it stays out of
    /// ~/Library/Preferences.
    let suite: String

    private let own: Domain
    private let lock = NSLock()
    private var arguments: [String: Any] = [:]
    private var searched: [Domain] = []
    private var registered: [String: Any] = [:]

    init() {
        let folder: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("napcat-defaults-\(UUID().uuidString)")
        suite = folder.appendingPathComponent("suite").path
        own = Domain()
        Domain.named.keep(own, as: suite)
        super.init(suiteName: suite)!
    }

    /// Another instance over `scratch`'s domain, as a relaunch opens it: the
    /// domain's values are there; the launch arguments, the search list and
    /// what was registered are its own.
    init(over scratch: ScratchDefaults) {
        suite = scratch.suite
        own = scratch.own
        super.init(suiteName: suite)!
    }

    /// Empties the domain and forgets its name.
    func discard() {
        own.replace(with: [:])
        Domain.named.keep(nil, as: suite)
    }

    // MARK: - Reading

    override func object(forKey defaultName: String) -> Any? {
        let (argument, suites, fallback): (Any?, [Domain], Any?) = lock.withLock {
            (arguments[defaultName], searched, registered[defaultName])
        }
        if let argument { return argument }
        for domain in [own] + suites {
            if let value = domain.all[defaultName] { return value }
        }
        return fallback
    }

    override func dictionaryRepresentation() -> [String: Any] {
        let (first, suites, fallback): ([String: Any], [Domain], [String: Any]) = lock.withLock {
            (arguments, searched, registered)
        }
        let stored: [String: Any] = ([own] + suites).reversed().reduce(fallback) { found, domain in
            found.merging(domain.all) { $1 }
        }
        return stored.merging(first) { $1 }
    }

    /// Text is on as "1", "yes" or "true", in any case, and off as any other.
    override func bool(forKey defaultName: String) -> Bool {
        let value: Any? = object(forKey: defaultName)
        guard let text = value as? String else { return (value as? NSNumber)?.boolValue ?? false }
        return ["1", "yes", "true"].contains { text.caseInsensitiveCompare($0) == .orderedSame }
    }

    /// Text is a whole number, held to 32 bits, when it ends with that
    /// number's last digit, and 0 as any other. It is matched as an
    /// `NSString`, where an accented 9 is a 9 and an accent.
    override func integer(forKey defaultName: String) -> Int {
        let value: Any? = object(forKey: defaultName)
        guard let text = value as? String else { return (value as? NSNumber)?.intValue ?? 0 }
        let found: NSRange = (text as NSString).range(of: "^[^0-9]*[0-9]+\\z", options: .regularExpression)
        let endsWithIt: Bool = found.location != NSNotFound
        return endsWithIt ? Int(CFStringGetIntValue(text as CFString)) : 0
    }

    override func double(forKey defaultName: String) -> Double {
        let value: Any? = object(forKey: defaultName)
        return (value as? NSNumber)?.doubleValue ?? (value as? NSString)?.doubleValue ?? 0
    }

    override func float(forKey defaultName: String) -> Float { Float(double(forKey: defaultName)) }

    override func string(forKey defaultName: String) -> String? {
        let value: Any? = object(forKey: defaultName)
        return (value as? String) ?? (value as? NSNumber)?.stringValue
    }

    override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    override func array(forKey defaultName: String) -> [Any]? { object(forKey: defaultName) as? [Any] }
    override func stringArray(forKey defaultName: String) -> [String]? { object(forKey: defaultName) as? [String] }
    override func dictionary(forKey defaultName: String) -> [String: Any]? { object(forKey: defaultName) as? [String: Any] }

    /// A file URL is kept as its path, any other as its archive, as the
    /// preferences keep one. So text is a path, whatever it spells, and
    /// empty text is none. Text with a NUL is no URL here, wherever the NUL
    /// is; where it is the last character, a real domain may read a path.
    override func url(forKey defaultName: String) -> URL? {
        let value: Any? = object(forKey: defaultName)
        if let path = value as? String {
            guard !path.isEmpty, !path.unicodeScalars.contains("\0") else { return nil }
            return NSURL(fileURLWithPath: (path as NSString).expandingTildeInPath) as URL
        }
        guard let archive = value as? Data else { return nil }
        return (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSURL.self, from: archive)) as URL?
    }

    // MARK: - Writing

    override func set(_ value: Any?, forKey defaultName: String) {
        own.set(value.map(Self.propertyList), forKey: defaultName)
    }

    override func set(_ value: Bool, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Int, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }

    /// `set(nil, forKey:)` comes here, and removes.
    override func set(_ url: URL?, forKey defaultName: String) {
        guard let url else { return set(nil as Any?, forKey: defaultName) }
        guard !url.isFileURL else { return set((url.path as NSString).abbreviatingWithTildeInPath as Any?, forKey: defaultName) }
        set(try? NSKeyedArchiver.archivedData(withRootObject: url, requiringSecureCoding: true), forKey: defaultName)
    }

    override func removeObject(forKey defaultName: String) { own.set(nil, forKey: defaultName) }

    override func register(defaults registrationDictionary: [String: Any]) {
        let values: [String: Any] = registrationDictionary.mapValues(Self.propertyList)
        lock.withLock { registered.merge(values) { $1 } }
    }

    // MARK: - Volatile domains: the launch arguments and what was registered

    override func volatileDomain(forName domainName: String) -> [String: Any] {
        lock.withLock {
            switch domainName {
            case Self.argumentDomain: return arguments
            case Self.registrationDomain: return registered
            default: return [:]
            }
        }
    }

    override func setVolatileDomain(_ domain: [String: Any], forName domainName: String) {
        let values: [String: Any] = domain.mapValues(Self.propertyList)
        lock.withLock {
            switch domainName {
            case Self.argumentDomain: arguments = values
            case Self.registrationDomain: registered = values
            default: preconditionFailure("no volatile domain of ScratchDefaults: \(domainName)")
            }
        }
    }

    // MARK: - Domains by name: those of this process's `ScratchDefaults`

    override func addSuite(named suiteName: String) {
        guard let domain = Domain.named.domain(suiteName) else { preconditionFailure("no ScratchDefaults: \(suiteName)") }
        lock.withLock { searched.append(domain) }
    }

    override func removeSuite(named suiteName: String) {
        let domain: Domain? = Domain.named.domain(suiteName)
        lock.withLock { searched.removeAll { $0 === domain } }
    }

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        let values: [String: Any] = Domain.named.domain(domainName)?.all ?? [:]
        return values.isEmpty ? nil : values
    }

    override func setPersistentDomain(_ domain: [String: Any], forName domainName: String) {
        Domain.named.domain(domainName)?.replace(with: domain.mapValues(Self.propertyList))
    }

    override func removePersistentDomain(forName domainName: String) {
        Domain.named.domain(domainName)?.replace(with: [:])
    }

    /// A copy as the preferences hold it (`NSNumber`, `NSString` …). They
    /// raise for a value that is no property list; so does this.
    private static func propertyList(_ value: Any) -> Any {
        guard let copy = CFPropertyListCreateDeepCopy(nil, value as CFPropertyList, 0) else {
            preconditionFailure("not a property list: \(type(of: value))")
        }
        return copy
    }

    /// The values of one domain. Every instance over it holds this one.
    private final class Domain: @unchecked Sendable {
        /// The domains of this process, by name.
        static let named = Names()

        private let lock = NSLock()
        private var values: [String: Any] = [:]

        var all: [String: Any] { lock.withLock { values } }
        func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
        func replace(with new: [String: Any]) { lock.withLock { values = new } }

        final class Names: @unchecked Sendable {
            private let lock = NSLock()
            private var domains: [String: Domain] = [:]

            func domain(_ name: String) -> Domain? { lock.withLock { domains[name] } }
            func keep(_ domain: Domain?, as name: String) { lock.withLock { domains[name] = domain } }
        }
    }
}
