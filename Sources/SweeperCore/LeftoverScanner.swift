import Foundation

/// One file or folder that belongs to the app.
public struct Leftover: Identifiable, Equatable, Hashable {
    public enum Reason: String, Equatable, Hashable {
        /// the app bundle itself
        case app
        /// named after the app's bundle identifier: certain
        case bundleID
        /// named like the app: very likely, but worth a look
        case name
    }

    public var id: String { url.path }
    public let url: URL
    /// Where it was found, e.g. "Application Support", "Caches"
    public let category: String
    public let reason: Reason
    public let size: Int64
    /// In /Library or /Applications owned by another user: macOS asks for an admin password
    public let system: Bool

    public init(url: URL, category: String, reason: Reason, size: Int64, system: Bool) {
        self.url = url
        self.category = category
        self.reason = reason
        self.size = size
        self.system = system
    }
}

/// Looks through the places apps keep their data, settings and caches. Only ever lists, never changes anything.
public struct LeftoverScanner {
    /// Folders inside ~/Library where apps leave things, one level deep.
    public static let userPlaces = [
        "Application Support", "Application Scripts", "Caches", "Containers", "Group Containers",
        "Preferences", "Preferences/ByHost", "Saved Application State", "Logs", "Logs/DiagnosticReports",
        "HTTPStorages", "WebKit", "Cookies", "LaunchAgents", "Autosave Information", "Internet Plug-Ins",
        "Services", "QuickLook", "Screen Savers", "Address Book Plug-Ins", "Application Support/CrashReporter",
    ]
    /// Folders inside /Library
    public static let systemPlaces = [
        "Application Support", "Caches", "Preferences", "LaunchAgents", "LaunchDaemons",
        "PrivilegedHelperTools", "Logs", "Logs/DiagnosticReports",
    ]
    /// Folders shared by many apps of one vendor: never matched by name alone
    static let sharedNames: Set<String> = [
        "google", "microsoft", "adobe", "apple", "mozilla", "jetbrains", "electron", "app", "application",
        "helper", "update", "updater", "crashpad", "logs", "cache", "caches", "data", "default", "settings",
    ]

    let userLibrary: URL
    let systemLibrary: URL
    let fileManager: FileManager

    public init(userLibrary: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library"),
                systemLibrary: URL = URL(fileURLWithPath: "/Library"),
                fileManager: FileManager = .default) {
        self.userLibrary = userLibrary
        self.systemLibrary = systemLibrary
        self.fileManager = fileManager
    }

    /// The app itself first, then everything it left, the certain ones before the ones found by name.
    public func scan(_ app: AppInfo) -> [Leftover] {
        var found: [Leftover] = [Leftover(url: app.url, category: "App", reason: .app,
                                          size: Self.size(of: app.url, fileManager), system: !isWritableByUser(app.url))]
        var seen: Set<String> = [app.url.path]
        let names = Self.matchableNames(app)
        for (root, places, system) in [(userLibrary, Self.userPlaces, false), (systemLibrary, Self.systemPlaces, true)] {
            for place in places {
                let dir = root.appendingPathComponent(place)
                guard let children = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
                for child in children {
                    guard !seen.contains(child.path), let reason = Self.match(child.lastPathComponent, bundleID: app.bundleID, names: names) else { continue }
                    // Inside the app being removed: already covered by the app itself
                    if child.path.hasPrefix(app.url.path + "/") { continue }
                    seen.insert(child.path)
                    found.append(Leftover(url: child, category: place, reason: reason,
                                          size: Self.size(of: child, fileManager), system: system))
                }
            }
        }
        let first = found.removeFirst()
        found.sort { ($0.reason == .bundleID ? 0 : 1, $0.category, $0.url.path) < ($1.reason == .bundleID ? 0 : 1, $1.category, $1.url.path) }
        return [first] + found
    }

    /// The app's names that are specific enough to match a folder on their own.
    static func matchableNames(_ app: AppInfo) -> [String] {
        var out: [String] = []
        for name in [app.name] + app.otherNames {
            for variant in [name, name.replacingOccurrences(of: " ", with: "")] {
                let key = variant.lowercased()
                guard key.count >= 4, !sharedNames.contains(key), !out.contains(key) else { continue }
                out.append(key)
            }
        }
        return out
    }

    /// Does a file or folder named `item` belong to the app?
    static func match(_ item: String, bundleID: String?, names: [String]) -> Leftover.Reason? {
        let lower = item.lowercased()
        if let bid = bundleID?.lowercased(), bid.split(separator: ".").count >= 2 {
            // com.x.app, com.x.app.plist, com.x.app.savedState, com.x.app.ShipIt, com.x.app.<UUID>.plist (ByHost)
            if lower == bid || lower.hasPrefix(bid + ".") { return .bundleID }
            // Group Containers: TEAMID.com.x.app or group.com.x.app
            if lower.hasSuffix("." + bid) || lower.contains("." + bid + ".") { return .bundleID }
        }
        // The name exactly, with or without an extension: "Granola", "Granola.plist", "granola.log"
        let stem = (lower as NSString).deletingPathExtension
        if names.contains(lower) || names.contains(stem) { return .name }
        return nil
    }

    func isWritableByUser(_ url: URL) -> Bool {
        fileManager.isWritableFile(atPath: url.deletingLastPathComponent().path) && fileManager.isWritableFile(atPath: url.path)
    }

    /// Bytes on disk, following no links.
    static func size(of url: URL, _ fm: FileManager) -> Int64 {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        func own(_ u: URL) -> Int64 {
            let v = try? u.resourceValues(forKeys: Set(keys))
            return Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
        }
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        if values?.isSymbolicLink == true || values?.isDirectory != true { return own(url) }
        var total: Int64 = 0
        if let walker = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) {
            for case let item as URL in walker { total += own(item) }
        }
        return total
    }
}
