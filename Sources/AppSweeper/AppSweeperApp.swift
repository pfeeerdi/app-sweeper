import AppKit
import SwiftUI

@main
struct AppSweeperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = SweeperModel.shared

    var body: some Scene {
        Window("App Sweeper", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 560, minHeight: 440)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose App…") { model.chooseApp() }
                    .keyboardShortcut("o")
            }
        }
    }
}

/// Apps dropped on the Dock icon or opened with "Open With → App Sweeper"
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in SweeperModel.shared.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
