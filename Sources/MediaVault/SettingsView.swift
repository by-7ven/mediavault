import AppKit
import MediaVaultCore
import SwiftUI

/// Réglages (⌘,). Chaque changement s'applique tout de suite.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Bibliothèque") {
                LabeledContent("Dossier") {
                    HStack {
                        Text(model.libraryPath).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Button("Choisir…") { chooseFolder() }
                    }
                }
            }
            Section("Téléchargements") {
                Picker("Qualité vidéo maximale", selection: $model.maxHeight) {
                    Text("720p").tag(720)
                    Text("1080p (recommandé)").tag(1080)
                    Text("1440p").tag(1440)
                    Text("4K").tag(2160)
                }
                Picker("Format audio", selection: $model.audioFormat) {
                    Text("MP3").tag("mp3")
                    Text("M4A (AAC)").tag("m4a")
                }
            }
            Section("Outils") {
                LabeledContent("yt-dlp") {
                    HStack {
                        Text(model.ytdlpVersion ?? "introuvable").foregroundStyle(.secondary)
                        if case .available(let latest) = model.ytdlpUpdate {
                            Button("Installer \(latest)") { model.installYtdlpUpdate() }
                        } else {
                            Button("Vérifier") { Task { await model.checkForYtdlpUpdate(force: true) } }
                                .disabled(model.tools == nil || model.ytdlpUpdate == .checking)
                        }
                    }
                }
                LabeledContent("ffmpeg") {
                    Text(model.tools?.ffmpeg?.path ?? "introuvable").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                ToolStatus()
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding(.vertical, 8)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        panel.directoryURL = URL(fileURLWithPath: model.libraryPath)
        if panel.runModal() == .OK, let url = panel.url {
            model.changeLibraryFolder(to: url)
        }
    }
}
