import Foundation

/// What App Sweeper needs to know about an app bundle to find what it left behind.
public struct AppInfo: Equatable {
    public let url: URL
    /// The name shown in Finder, e.g. "Granola"
    public let name: String
    /// CFBundleIdentifier, e.g. "com.granola.app"
    public let bundleID: String?
    public let version: String?
    /// CFBundleExecutable and CFBundleName, when they differ from `name`: Electron apps often store data under those
    public let otherNames: [String]

    public init(url: URL, name: String, bundleID: String?, version: String?, otherNames: [String] = []) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.otherNames = otherNames
    }

    public enum LoadError: Error, Equatable, CustomStringConvertible {
        case notAnApp
        case systemApp

        public var description: String {
            switch self {
            case .notAnApp: return "This is not an app."
            case .systemApp: return "This app is part of macOS and can't be removed."
            }
        }
    }

    /// Reads Contents/Info.plist. Refuses anything that isn't an .app bundle and apps that ship with macOS.
    public static func load(_ url: URL) throws -> AppInfo {
        let url = url.standardizedFileURL
        guard url.pathExtension.lowercased() == "app" else { throw LoadError.notAnApp }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            throw LoadError.notAnApp
        }
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        var plist: [String: Any] = [:]
        if let data = try? Data(contentsOf: plistURL),
           let parsed = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            plist = parsed
        }
        let bundleID = (plist["CFBundleIdentifier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if url.path.hasPrefix("/System/") || bundleID?.lowercased().hasPrefix("com.apple.") == true {
            throw LoadError.systemApp
        }
        let fileName = url.deletingPathExtension().lastPathComponent
        let name = (plist["CFBundleDisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fileName
        let others = [plist["CFBundleName"] as? String, plist["CFBundleExecutable"] as? String, fileName]
            .compactMap { $0 }
            .filter { !$0.isEmpty && $0.caseInsensitiveCompare(name) != .orderedSame }
        var unique: [String] = []
        for other in others where !unique.contains(where: { $0.caseInsensitiveCompare(other) == .orderedSame }) {
            unique.append(other)
        }
        let version = plist["CFBundleShortVersionString"] as? String ?? plist["CFBundleVersion"] as? String
        return AppInfo(url: url, name: name, bundleID: bundleID, version: version, otherNames: unique)
    }
}
