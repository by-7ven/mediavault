import Foundation

public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case video, audio, image

    static let extensions: [MediaKind: Set<String>] = [
        .video: ["mp4", "m4v", "mov", "webm", "mkv", "avi"],
        .audio: ["mp3", "m4a", "aac", "wav", "flac", "opus", "ogg", "aiff"],
        .image: ["jpg", "jpeg", "png", "heic", "webp", "gif"],
    ]

    public static func of(_ url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        return extensions.first { $0.value.contains(ext) }?.key
    }

    public var label: String {
        switch self {
        case .video: return "Vidéos"
        case .audio: return "Audios"
        case .image: return "Images"
        }
    }

    /// Sous-dossier de rangement (noms sans accents, pour rester compatibles partout).
    public var folderName: String {
        switch self {
        case .video: return "Videos"
        case .audio: return "Audios"
        case .image: return "Images"
        }
    }
}

public struct MediaItem: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var title: String
    public var kind: MediaKind
    public var source: URL?
    public var platform: Platform
    public var addedAt: Date
    public var duration: Double?
    public var size: Int64
    public var favorite: Bool
    /// Vignette d'origine (celle de la plateforme), quand le fichier vient d'un lien.
    public var thumbnail: URL? = nil

    public var url: URL { URL(fileURLWithPath: path) }
}

/// Ce que MediaVault retient d'un fichier, en plus du fichier lui-même.
public struct ItemMetadata: Codable, Hashable, Sendable {
    public var title: String?
    public var source: URL?
    public var platform: Platform?
    public var addedAt: Date?
    public var duration: Double?
    public var favorite: Bool?
    public var thumbnail: URL?

    public init(title: String? = nil, source: URL? = nil, platform: Platform? = nil,
                addedAt: Date? = nil, duration: Double? = nil, favorite: Bool? = nil,
                thumbnail: URL? = nil) {
        self.thumbnail = thumbnail
        self.title = title
        self.source = source
        self.platform = platform
        self.addedAt = addedAt
        self.duration = duration
        self.favorite = favorite
    }
}

/// Bibliothèque = les fichiers du dossier choisi, enrichis par un petit index JSON.
/// Le dossier reste la référence : un fichier ajouté à la main y apparaît aussi.
public final class LibraryStore: @unchecked Sendable {
    public let root: URL
    let metadataFile: URL
    let legacyFile: URL?
    private let lock = NSLock()
    private var metadata: [String: ItemMetadata]

    public init(root: URL, metadataFile: URL, legacyFile: URL? = nil) {
        self.root = root
        self.metadataFile = metadataFile
        self.legacyFile = legacyFile
        self.metadata = LibraryStore.load(metadataFile)
        importLegacyIfNeeded()
    }

    public func scan(fileManager: FileManager = .default) -> [MediaItem] {
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .creationDateKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        let snapshot = lock.guarded { metadata }
        var items: [MediaItem] = []
        for case let url as URL in enumerator {
            guard let kind = MediaKind.of(url), !LibraryStore.isTemporary(url),
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .creationDateKey]),
                  values.isRegularFile == true
            else { continue }
            let path = LibraryStore.key(url.path)
            let meta = snapshot[path] ?? ItemMetadata()
            items.append(MediaItem(
                path: path,
                title: meta.title ?? TitleCleaner.title(fromFilename: url.lastPathComponent),
                kind: kind,
                source: meta.source,
                platform: meta.platform ?? meta.source.flatMap { $0.host }.map(Platform.detect(host:)) ?? .local,
                addedAt: meta.addedAt ?? values.creationDate ?? .distantPast,
                duration: meta.duration,
                size: Int64(values.fileSize ?? 0),
                favorite: meta.favorite ?? false,
                thumbnail: meta.thumbnail
            ))
        }
        return items.sorted { $0.addedAt > $1.addedAt }
    }

    public func record(_ path: String, _ update: ItemMetadata) {
        let path = LibraryStore.key(path)
        lock.guarded {
            var current = metadata[path] ?? ItemMetadata()
            current.title = update.title ?? current.title
            current.source = update.source ?? current.source
            current.platform = update.platform ?? current.platform
            current.addedAt = update.addedAt ?? current.addedAt ?? Date()
            current.duration = update.duration ?? current.duration
            current.favorite = update.favorite ?? current.favorite
            current.thumbnail = update.thumbnail ?? current.thumbnail
            metadata[path] = current
        }
        save()
    }

    public func setFavorite(_ path: String, _ favorite: Bool) {
        record(path, ItemMetadata(favorite: favorite))
    }

    /// Met le fichier à la Corbeille (récupérable) et oublie ses métadonnées.
    public func trash(_ path: String, fileManager: FileManager = .default) throws {
        try fileManager.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        lock.guarded { _ = metadata.removeValue(forKey: LibraryStore.key(path)) }
        save()
    }

    public func folder(for kind: MediaKind) -> URL {
        root.appendingPathComponent(kind.folderName, isDirectory: true)
    }

    /// Clé stable d'un fichier : `/var/…` et `/private/var/…` désignent le même dossier.
    static func key(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func isTemporary(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasSuffix(".part") || name.contains(".part-Frag") || name.hasSuffix(".ytdl")
            || name.hasSuffix(".temp") || name.range(of: #"\.f\d{2,4}\.[a-z0-9]+$"#, options: .regularExpression) != nil
    }

    // MARK: - Stockage

    private static func load(_ file: URL) -> [String: ItemMetadata] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: ItemMetadata].self, from: data)) ?? [:]
    }

    private func save() {
        let snapshot = lock.guarded { metadata }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: metadataFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: metadataFile, options: .atomic)
    }

    /// Reprend la source et la date depuis un index au format précédent (« library.json »).
    /// Lecture seule : ce fichier n'est jamais modifié.
    private func importLegacyIfNeeded() {
        guard let legacyFile, metadata.isEmpty,
              let data = try? Data(contentsOf: legacyFile),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return }
        let iso = ISO8601DateFormatter()
        for entry in entries {
            guard let path = entry["urlPath"] as? String else { continue }
            let source = (entry["source"] as? String).flatMap(URL.init(string:)).map(LinkDetector.clean)
            metadata[LibraryStore.key(path)] = ItemMetadata(
                source: source,
                platform: source?.host.map(Platform.detect(host:)),
                addedAt: (entry["createdAt"] as? String).flatMap(iso.date(from:)),
                favorite: entry["isFavorite"] as? Bool
            )
        }
        if !metadata.isEmpty { save() }
    }
}

extension NSLock {
    func guarded<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
