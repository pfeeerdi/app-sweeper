import AppKit
import SweeperCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: SweeperModel
    @State private var dropTargeted = false

    var body: some View {
        Group {
            switch model.state {
            case .empty: DropZone(targeted: dropTargeted)
            case let .scanning(app): ScanningView(app: app)
            case let .ready(app, items): LeftoverList(app: app, items: items)
            case let .done(result): DoneView(result: result)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in SweeperModel.shared.open(url) }
            }
            return true
        }
        .alert("Can't remove this", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
        .alert("\(model.runningApp?.localizedName ?? "The app") is running",
               isPresented: Binding(get: { model.runningApp != nil }, set: { if !$0 { model.runningApp = nil } })) {
            Button("Quit and Move to Trash") { model.quitRunningAppThenTrash() }
            Button("Force Quit and Move to Trash", role: .destructive) { model.quitRunningAppThenTrash(force: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It has to quit before its files can be moved to the Trash.")
        }
    }
}

// MARK: - Empty

private struct DropZone: View {
    @EnvironmentObject private var model: SweeperModel
    let targeted: Bool

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "trash.circle")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
            Text("Drop an app here")
                .font(.title2.weight(.semibold))
            Text("App Sweeper finds its settings, caches and support files.\nNothing is removed until you click Move to Trash.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Choose App…") { model.chooseApp() }
                .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(16)
        )
    }
}

private struct ScanningView: View {
    let app: AppInfo
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Looking for files of \(app.name)…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - List

private struct LeftoverList: View {
    @EnvironmentObject private var model: SweeperModel
    let app: AppInfo
    let items: [Leftover]
    @State private var confirming = false

    private var chosen: [Leftover] { items.filter { model.selected.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.title3.weight(.semibold))
                    Text([app.version.map { "Version \($0)" }, app.bundleID].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button("Other App…") { model.reset() }
            }
            .padding()

            Divider()

            List {
                ForEach(items) { item in
                    LeftoverRow(item: item, isOn: Binding(
                        get: { model.selected.contains(item.id) },
                        set: { on in if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) } }
                    ))
                }
            }
            .listStyle(.inset)

            Divider()

            HStack {
                Button(chosen.count == items.count ? "Select None" : "Select All") {
                    model.selected = chosen.count == items.count ? [] : Set(items.map(\.id))
                }
                Text("\(chosen.count) of \(items.count) selected · \(Self.bytes(chosen.reduce(0) { $0 + $1.size }))")
                    .foregroundStyle(.secondary)
                Spacer()
                if model.working { ProgressView().controlSize(.small) }
                Button("Move to Trash", role: .destructive) { confirming = true }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(chosen.isEmpty || model.working)
            }
            .padding()
        }
        .confirmationDialog("Move \(chosen.count) item\(chosen.count == 1 ? "" : "s") to the Trash?",
                            isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { model.moveToTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(Self.bytes(chosen.reduce(0) { $0 + $1.size })). You can put them back from the Trash until you empty it.")
        }
    }

    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

private struct LeftoverRow: View {
    let item: Leftover
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(item.category)
                    if item.reason == .name {
                        Badge(text: "matched by name", color: .orange)
                            .help("Named like the app, not after its identifier. Check that it really belongs to it.")
                    }
                    if item.system {
                        Badge(text: "needs admin", color: .secondary)
                            .help("Outside your home folder. macOS asks for an administrator password.")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(Self.shortPath(item.url))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            Text(LeftoverList.bytes(item.size))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }

    static func shortPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        return path.hasPrefix(home) ? "~" + String(path.dropFirst(home.count)) : path
    }
}

private struct Badge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Done

private struct DoneView: View {
    @EnvironmentObject private var model: SweeperModel
    let result: SweeperModel.SweepResult

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: result.failed.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(result.failed.isEmpty ? Color.green : Color.orange)
            Text(result.failed.isEmpty ? "\(result.app.name) is gone" : "Some items were not moved")
                .font(.title2.weight(.semibold))
            Text("Moved \(result.moved.count) item\(result.moved.count == 1 ? "" : "s") to the Trash (\(LeftoverList.bytes(result.moved.reduce(0) { $0 + $1.size }))).")
                .foregroundStyle(.secondary)
            if !result.failed.isEmpty {
                List(result.failed) { failure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(failure.item.url.path).font(.callout).lineLimit(1).truncationMode(.middle)
                        Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxHeight: 180)
            }
            HStack {
                Button("Open Trash") {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
                }
                Button("Remove Another App") { model.reset() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
