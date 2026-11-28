import AppKit
import MediaVaultCore
import SwiftUI

@main
struct MediaVaultApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("MediaVault") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(after: .pasteboard) {
                Button("Coller un lien") {
                    model.selection = .new
                    model.pasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lancée depuis le Terminal (`swift run`), l'app doit passer au premier plan.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 260)
        } detail: {
            Group {
                switch model.selection ?? .new {
                case .new: NewView()
                case .queue: QueueView()
                case .library, .favorites: LibraryView(selection: model.selection)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            loadFiles(providers)
            return true
        }
    }

    private func loadFiles(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL, MediaKind.of(url) != nil else { return }
                Task { @MainActor in
                    if !model.droppedFiles.contains(url) { model.droppedFiles.append(url) }
                    model.input = ""
                    model.selection = .new
                }
            }
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            Label("Nouveau", systemImage: "plus.circle").tag(SidebarItem.new)
            Label {
                HStack {
                    Text("File d'attente")
                    Spacer()
                    if model.activeJobCount > 0 {
                        Text("\(model.activeJobCount)").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            } icon: {
                Image(systemName: "arrow.down.circle")
            }
            .tag(SidebarItem.queue)

            Section("Bibliothèque") {
                libraryRow("Tout", icon: "square.grid.2x2", item: .library(nil), count: model.items.count)
                libraryRow("Vidéos", icon: "film", item: .library(.video), count: model.items.filter { $0.kind == .video }.count)
                libraryRow("Audios", icon: "music.note", item: .library(.audio), count: model.items.filter { $0.kind == .audio }.count)
                libraryRow("Images", icon: "photo", item: .library(.image), count: model.items.filter { $0.kind == .image }.count)
                libraryRow("Favoris", icon: "star", item: .favorites, count: model.items.filter(\.favorite).count)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { ToolStatus().padding(10) }
    }

    @ViewBuilder
    private func libraryRow(_ title: String, icon: String, item: SidebarItem, count: Int) -> some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            }
        } icon: {
            Image(systemName: icon)
        }
        .tag(item)
    }
}

/// État de yt-dlp en bas de la barre latérale. Un bouton n'apparaît que
/// lorsqu'une mise à jour est réellement disponible.
struct ToolStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.medium))
                if let subtitle {
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            switch model.ytdlpUpdate {
            case .available:
                Button("Installer") { model.installYtdlpUpdate() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            case .checking, .installing:
                ProgressView().controlSize(.mini)
            case .failed:
                Button("Réessayer") { model.installYtdlpUpdate() }
                    .controlSize(.small)
            default:
                EmptyView()
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.checkForYtdlpUpdate() }
        }
    }

    private var version: String { model.ytdlpVersion ?? "…" }

    private var title: String {
        guard model.tools != nil else { return "yt-dlp introuvable" }
        switch model.ytdlpUpdate {
        case .available: return "Mise à jour disponible"
        case .installing: return "Installation de yt-dlp…"
        case .justUpdated: return "yt-dlp a été mis à jour"
        case .upToDate: return "yt-dlp à jour"
        case .checking: return "Vérification de yt-dlp…"
        case .failed: return "Mise à jour échouée"
        case .unknown: return "yt-dlp"
        }
    }

    private var subtitle: String? {
        switch model.ytdlpUpdate {
        case .available(let latest): return "\(version) → \(latest)"
        case .failed(let message): return message
        default: return model.tools == nil ? nil : version
        }
    }

    private var dotColor: Color {
        guard model.tools != nil else { return .red }
        switch model.ytdlpUpdate {
        case .available: return .orange
        case .failed: return .red
        default: return .green
        }
    }
}
