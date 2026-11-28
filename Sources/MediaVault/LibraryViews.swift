import AppKit
import MediaVaultCore
import QuickLookThumbnailing
import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("File d'attente").font(.largeTitle.weight(.semibold))
                    Text("Deux éléments à la fois. Le reste attend son tour.").foregroundStyle(.secondary)
                }
                Spacer()
                if model.jobs.contains(where: { !$0.status.isActive }) {
                    Button("Retirer les terminés") { model.clearFinished() }
                }
            }
            if model.jobs.isEmpty {
                ContentUnavailable(
                    title: "Rien en cours",
                    message: "Colle un ou plusieurs liens dans « Nouveau » pour les télécharger ici.",
                    systemImage: "arrow.down.circle"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.jobs) { job in
                            JobRow(job: job)
                        }
                    }
                }
            }
        }
        .padding(28)
    }
}

struct JobRow: View {
    @EnvironmentObject private var model: AppModel
    let job: Job

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if job.platform == .local, case .extractAudio(let file) = job.work {
                    FileThumbnail(url: file)
                } else if job.platform == .local, case .convertToMP4(let file) = job.work {
                    FileThumbnail(url: file)
                } else {
                    RemoteThumbnail(url: job.thumbnail, duration: job.duration)
                }
            }
            .frame(width: 96, height: 54)

            VStack(alignment: .leading, spacing: 5) {
                Text(job.title).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    PlatformBadge(platform: job.platform)
                    Text(job.detail).font(.caption).foregroundStyle(.secondary)
                }
                switch job.status {
                case .running:
                    if let progress = job.progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(job.phase).font(.caption).foregroundStyle(.secondary)
                case .waiting:
                    Text("En attente").font(.caption).foregroundStyle(.secondary)
                case .finished:
                    Label("Terminé", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                        .lineLimit(2)
                case .cancelled:
                    Text("Annulé").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch job.status {
            case .waiting, .running:
                Button("Annuler") { model.cancel(job) }
            case .finished:
                if let output = job.output {
                    Button("Ouvrir") { model.open(output) }
                    Button { model.reveal(output) } label: { Image(systemName: "magnifyingglass") }
                        .help("Afficher dans le Finder")
                }
            case .failed, .cancelled:
                Button("Réessayer") { model.retry(job) }
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    let selection: SidebarItem?
    @State private var selected: MediaItem.ID?

    private var title: String {
        switch selection {
        case .library(let kind?): return kind.label
        case .favorites: return "Favoris"
        default: return "Bibliothèque"
        }
    }

    var body: some View {
        let items = model.filteredItems(for: selection)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.largeTitle.weight(.semibold))
                Text("\(items.count)").font(.title2).foregroundStyle(.secondary)
                Spacer()
                Button { model.open(model.library.root) } label: {
                    Label("Ouvrir le dossier", systemImage: "folder")
                }
            }
            if items.isEmpty {
                ContentUnavailable(
                    title: model.searchText.isEmpty ? "Rien pour l'instant" : "Aucun résultat",
                    message: model.searchText.isEmpty
                        ? "Les fichiers téléchargés apparaissent ici, avec leur miniature et leur source."
                        : "Aucun titre ne contient « \(model.searchText) ».",
                    systemImage: "square.grid.2x2"
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 18, alignment: .top)], spacing: 20) {
                        ForEach(items) { item in
                            LibraryCard(item: item, selected: selected == item.id)
                                .onTapGesture { selected = item.id }
                                .simultaneousGesture(TapGesture(count: 2).onEnded { model.open(item.url) })
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
        .padding(28)
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Rechercher un titre")
        .onDeleteCommand {
            if let id = selected, let item = items.first(where: { $0.id == id }) {
                model.trash(item)
                selected = nil
            }
        }
        .onAppear { model.refreshLibrary() }
    }
}

struct LibraryCard: View {
    @EnvironmentObject private var model: AppModel
    let item: MediaItem
    var selected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Cadre 16:9 fixe : toutes les vignettes ont la même taille, rognées si besoin.
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if let remote = item.thumbnail {
                        RemoteThumbnail(url: remote)
                    } else {
                        FileThumbnail(url: item.url, kind: item.kind)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .bottomTrailing) {
                    if let duration = Format.duration(item.duration) {
                        Text(duration)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if item.favorite {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .padding(7)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                )
            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            HStack(spacing: 6) {
                PlatformBadge(platform: item.platform)
                Text(Format.size(item.size)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Ouvrir") { model.open(item.url) }
            Button("Afficher dans le Finder") { model.reveal(item.url) }
            if item.source != nil {
                Button("Copier le lien d'origine") { model.copySource(item) }
            }
            Button(item.favorite ? "Retirer des favoris" : "Ajouter aux favoris") { model.toggleFavorite(item) }
            Divider()
            Button("Mettre à la Corbeille") { model.trash(item) }
        }
        .help(item.source?.absoluteString ?? item.path)
    }
}

// MARK: - Petits composants

struct PlatformBadge: View {
    let platform: Platform

    var color: Color {
        switch platform {
        case .youtube: return .red
        case .tiktok: return .pink
        case .instagram: return .purple
        case .soundcloud: return .orange
        case .vimeo, .twitch: return .indigo
        case .x, .facebook: return .blue
        case .other, .local: return .gray
        }
    }

    var body: some View {
        Text(platform.label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct RemoteThumbnail: View {
    let url: URL?
    var duration: Double?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(.quaternary)
                        .overlay(Image(systemName: "play.rectangle").foregroundStyle(.secondary))
                }
            }
            if let text = Format.duration(duration) {
                Text(text)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(.white)
                    .padding(4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Miniature d'un fichier local, produite par Quick Look et gardée en mémoire.
struct FileThumbnail: View {
    let url: URL
    var kind: MediaKind?
    @State private var image: NSImage?

    private var isAudio: Bool { (kind ?? MediaKind.of(url)) == .audio }

    var body: some View {
        if isAudio {
            AudioTile(seed: url.lastPathComponent)
        } else {
            picture
        }
    }

    private var picture: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    Image(systemName: (kind ?? MediaKind.of(url)) == .audio ? "waveform" : "film")
                        .font(.title2).foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: url) { image = await ThumbnailCache.shared.thumbnail(for: url) }
    }
}

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    /// ffmpeg, pour les formats que Quick Look ne sait pas lire (WebM, MKV).
    var ffmpeg: URL?

    func thumbnail(for url: URL) async -> NSImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 480, height: 270), scale: 2, representationTypes: .thumbnail
        )
        // Vidéos : une image prise après le début (la première est souvent noire).
        var image = MediaKind.of(url) == .video ? await frameWithFFmpeg(url) : nil
        if image == nil {
            image = (try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request))?.nsImage
        }
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }

    /// Extrait une image à 3 s (ou au début pour les vidéos courtes), gardée sur disque.
    private func frameWithFFmpeg(_ url: URL) async -> NSImage? {
        guard let ffmpeg else { return nil }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.local.mediavault2/thumbs", isDirectory: true)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(url.path)|\(modified?.timeIntervalSince1970 ?? 0)"
        let name = String(key.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }, radix: 16)
        let file = folder.appendingPathComponent("\(name).jpg")
        if let image = NSImage(contentsOf: file) { return image }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for offset in ["8", "2", "0"] {
            let result = try? await ProcessRunner().run(ffmpeg, arguments: [
                "-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-ss", offset, "-i", url.path,
                "-frames:v", "1", "-vf", "scale=480:-2", file.path,
            ])
            if result?.status == 0, let image = NSImage(contentsOf: file) { return image }
        }
        return nil
    }
}

/// Tuile des fichiers audio : un dégradé (couleur tirée du nom) et une onde sonore.
struct AudioTile: View {
    let seed: String

    private var colors: [Color] {
        let palettes: [[Color]] = [
            [Color(red: 0.36, green: 0.20, blue: 0.80), Color(red: 0.85, green: 0.30, blue: 0.55)],
            [Color(red: 0.05, green: 0.45, blue: 0.55), Color(red: 0.20, green: 0.75, blue: 0.60)],
            [Color(red: 0.80, green: 0.40, blue: 0.15), Color(red: 0.95, green: 0.70, blue: 0.30)],
            [Color(red: 0.15, green: 0.25, blue: 0.55), Color(red: 0.35, green: 0.55, blue: 0.95)],
        ]
        return palettes[seed.unicodeScalars.reduce(0) { $0 + Int($1.value) } % palettes.count]
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                Image(systemName: "waveform")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            )
    }
}

/// Équivalent de ContentUnavailableView (macOS 14) pour rester compatible macOS 13.
struct ContentUnavailable: View {
    let title: String
    let message: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 38)).foregroundStyle(.secondary)
            Text(title).font(.title3.weight(.semibold))
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
