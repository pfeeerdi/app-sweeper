import AppKit
import SweeperCore
import UniformTypeIdentifiers

@MainActor
final class SweeperModel: ObservableObject {
    static let shared = SweeperModel()

    enum State {
        case empty
        case scanning(AppInfo)
        case ready(AppInfo, [Leftover])
        case done(SweepResult)
    }

    struct SweepResult {
        let app: AppInfo
        let moved: [Leftover]
        let failed: [Failure]
    }

    struct Failure: Identifiable {
        var id: String { item.id }
        let item: Leftover
        let reason: String
    }

    @Published private(set) var state: State = .empty
    /// Paths of the items that will go to the Trash
    @Published var selected: Set<String> = []
    @Published var error: String?
    @Published var runningApp: NSRunningApplication?
    @Published private(set) var working = false

    // MARK: Picking an app

    func chooseApp() {
        let panel = NSOpenPanel()
        panel.title = "Choose an app to remove"
        panel.prompt = "Choose"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL) {
        if working { return }
        let app: AppInfo
        do { app = try AppInfo.load(url) } catch {
            self.error = (error as? AppInfo.LoadError)?.description ?? error.localizedDescription
            return
        }
        if app.url.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL {
            self.error = "To remove App Sweeper, drag it to the Trash or run: brew uninstall --cask app-sweeper"
            return
        }
        state = .scanning(app)
        Task.detached(priority: .userInitiated) {
            let found = LeftoverScanner().scan(app)
            await MainActor.run {
                self.selected = Set(found.map(\.id))
                self.state = .ready(app, found)
            }
        }
    }

    func reset() {
        state = .empty
        selected = []
    }

    // MARK: Moving to the Trash

    /// Called by the button after the person confirmed. Quits the app first, when it is running.
    func moveToTrash() {
        guard case let .ready(app, items) = state else { return }
        if let running = runningInstance(of: app) {
            runningApp = running
            return
        }
        let chosen = items.filter { selected.contains($0.id) }
        guard !chosen.isEmpty else { return }
        working = true
        NSWorkspace.shared.recycle(chosen.map(\.url)) { trashed, error in
            Task { @MainActor in
                let movedPaths = Set(trashed.keys.map { $0.standardizedFileURL.path })
                let moved = chosen.filter { movedPaths.contains($0.url.standardizedFileURL.path) }
                let reason = error.map(Self.explain) ?? "Could not be moved."
                let failed = chosen.filter { !movedPaths.contains($0.url.standardizedFileURL.path) }.map { Failure(item: $0, reason: reason) }
                self.working = false
                self.state = .done(SweepResult(app: app, moved: moved, failed: failed))
            }
        }
    }

    func quitRunningAppThenTrash(force: Bool = false) {
        guard let running = runningApp else { return }
        if force { running.forceTerminate() } else { running.terminate() }
        working = true
        Task {
            var waited = 0
            while !running.isTerminated && waited < 50 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                waited += 1
            }
            working = false
            if running.isTerminated {
                runningApp = nil
                moveToTrash()
            } else {
                error = "\(running.localizedName ?? "The app") is still running. Quit it and try again."
                runningApp = nil
            }
        }
    }

    private func runningInstance(of app: AppInfo) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { running in
            if let bid = app.bundleID, running.bundleIdentifier == bid { return true }
            return running.bundleURL?.standardizedFileURL == app.url.standardizedFileURL
        }
    }

    private static func explain(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && (ns.code == NSFileWriteNoPermissionError || ns.code == NSFileReadNoPermissionError) {
            return "No permission. Give App Sweeper Full Disk Access in System Settings → Privacy & Security, then try again."
        }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError {
            return "Cancelled."
        }
        return ns.localizedDescription
    }
}
