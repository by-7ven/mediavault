import MediaVaultCore
import SwiftUI

/// L'écran principal : un seul champ, l'app reconnaît ce qu'on lui donne.
struct NewView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showClip = false
    @State private var clipStart = ""
    @State private var clipEnd = ""
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nouveau").font(.largeTitle.weight(.semibold))
                    Text("Colle un lien (ou plusieurs, un par ligne), ou dépose un fichier dans la fenêtre.")
                        .foregroundStyle(.secondary)
                }

                if let first = model.clipboardSuggestion.first {
                    let count = model.clipboardSuggestion.count
                    HStack(spacing: 10) {
                        Image(systemName: "doc.on.clipboard").foregroundStyle(.blue)
                        if count == 1 {
                            Text("Lien \(first.platform.label) copié :")
                            Text(first.url.absoluteString).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        } else {
                            Text("\(count) liens copiés")
                            Text(model.clipboardSuggestion.map(\.platform.label).joined(separator: ", "))
                                .lineLimit(1).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(count == 1 ? "Utiliser" : "Utiliser les \(count)") {
                            model.input = model.clipboardSuggestion.map(\.url.absoluteString).joined(separator: "\n")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(12)
                    .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }

                inputBox

                if !model.droppedFiles.isEmpty {
                    filesCard
                } else if model.links.count > 1 {
                    batchCard
                } else if model.links.count == 1 {
                    singleCard
                }

                RecentStrip()
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
        }
        .onAppear {
            focused = true
            model.checkClipboard()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.checkClipboard()
        }
    }

    /// Champ unique : une ligne centrée, qui s'agrandit quand on colle plusieurs liens.
    private var inputBox: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Colle un lien… https://", text: $model.input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(1...6)
                .focused($focused)
            if !model.input.isEmpty || !model.droppedFiles.isEmpty {
                Button { model.clearInput() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Effacer")
            }
            Button("Coller") { model.pasteFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(focused ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: focused ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    @ViewBuilder
    private var singleCard: some View {
        let link = model.links[0]
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                switch model.preview {
                case .ready(let info):
                    RemoteThumbnail(url: info.thumbnail, duration: info.duration)
                        .frame(width: 192, height: 108)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(info.title).font(.title3.weight(.semibold)).lineLimit(2)
                        HStack(spacing: 6) {
                            PlatformBadge(platform: link.platform)
                            Text([info.uploader, info.height.map { "\($0)p" }].compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        if info.isPlaylist {
                            Label("C'est une playlist : seule la vidéo du lien sera téléchargée.", systemImage: "info.circle")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                case .loading:
                    RoundedRectangle(cornerRadius: 8).fill(.quaternary).frame(width: 192, height: 108)
                        .overlay(ProgressView())
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lecture du lien…").font(.title3.weight(.semibold))
                        PlatformBadge(platform: link.platform)
                    }
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill").font(.title).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lien illisible").font(.title3.weight(.semibold))
                        Text(message).foregroundStyle(.secondary)
                        Text("Tu peux quand même essayer de le télécharger.").font(.caption).foregroundStyle(.secondary)
                    }
                case .idle:
                    EmptyView()
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Button { model.download(.video) } label: {
                    Label("Vidéo MP4", systemImage: "film")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command])
                Button { model.download(.audio) } label: {
                    Label("Audio \(model.audioFormat.uppercased())", systemImage: "music.note")
                }
                Button { showClip.toggle() } label: {
                    Label("Couper un extrait…", systemImage: "scissors")
                }
            }
            .controlSize(.large)

            if showClip {
                clipEditor
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    private var clipEditor: some View {
        let start = Format.seconds(from: clipStart)
        let end = Format.seconds(from: clipEnd)
        let range = start.flatMap { s in end.map { ClipRange(start: s, end: $0) } }
        let valid = range?.isValid == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("De")
                TextField("0:30", text: $clipStart).frame(width: 80)
                Text("à")
                TextField("1:00", text: $clipEnd).frame(width: 80)
                if let range, valid, let length = Format.duration(range.end - range.start) {
                    Text("Durée : \(length)").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                Button("Extrait vidéo") { model.download(.video, clip: range); resetClip() }
                    .disabled(!valid)
                Button("Extrait audio") { model.download(.audio, clip: range); resetClip() }
                    .disabled(!valid)
                if !clipStart.isEmpty, !clipEnd.isEmpty, !valid {
                    Text("Indique un début et une fin, par exemple 0:30 et 1:00.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private func resetClip() {
        showClip = false
        clipStart = ""
        clipEnd = ""
    }

    private var batchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(model.links.count) liens détectés").font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.links, id: \.url) { link in
                    HStack(spacing: 8) {
                        PlatformBadge(platform: link.platform)
                        Text(link.url.absoluteString).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 10) {
                Button { model.download(.video) } label: { Label("Tout en vidéo", systemImage: "film") }
                    .buttonStyle(.borderedProminent)
                Button { model.download(.audio) } label: {
                    Label("Tout en audio \(model.audioFormat.uppercased())", systemImage: "music.note")
                }
            }
            .controlSize(.large)
            Text("Les téléchargements passent dans la file d'attente, deux à la fois.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }

    private var filesCard: some View {
        let hasVideo = model.droppedFiles.contains { MediaKind.of($0) == .video }
        return VStack(alignment: .leading, spacing: 14) {
            Text(model.droppedFiles.count == 1 ? "Fichier déposé" : "\(model.droppedFiles.count) fichiers déposés")
                .font(.title3.weight(.semibold))
            ForEach(model.droppedFiles, id: \.self) { file in
                HStack(spacing: 10) {
                    FileThumbnail(url: file).frame(width: 64, height: 36)
                    Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
            }
            HStack(spacing: 10) {
                Button { model.process(files: model.droppedFiles) { .extractAudio($0) } } label: {
                    Label("Extraire l'audio (MP3)", systemImage: "music.note")
                }
                .buttonStyle(.borderedProminent)
                if hasVideo {
                    Button { model.process(files: model.droppedFiles) { .convertToMP4($0) } } label: {
                        Label("Convertir en MP4", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .controlSize(.large)
        }
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Les derniers fichiers ajoutés, sous le champ.
struct RecentStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let recent = Array(model.items.prefix(8))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Récemment ajoutés").font(.headline)
                    Spacer()
                    Button("Tout voir") { model.selection = .library(nil) }.buttonStyle(.link)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(recent) { item in
                        LibraryCard(item: item)
                    }
                }
            }
        }
    }
}
