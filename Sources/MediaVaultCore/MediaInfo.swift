import Foundation

/// Ce que yt-dlp sait d'un lien avant le téléchargement (sortie de `yt-dlp -J`).
public struct MediaInfo: Codable, Hashable, Sendable {
    public var title: String
    public var uploader: String?
    public var duration: Double?
    public var thumbnail: URL?
    public var width: Int?
    public var height: Int?
    public var webpageURL: URL?
    public var extractor: String?
    public var isPlaylist: Bool
    public var entryCount: Int?

    public init(
        title: String, uploader: String? = nil, duration: Double? = nil, thumbnail: URL? = nil,
        width: Int? = nil, height: Int? = nil, webpageURL: URL? = nil, extractor: String? = nil,
        isPlaylist: Bool = false, entryCount: Int? = nil
    ) {
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnail = thumbnail
        self.width = width
        self.height = height
        self.webpageURL = webpageURL
        self.extractor = extractor
        self.isPlaylist = isPlaylist
        self.entryCount = entryCount
    }

    /// Lit la sortie JSON de `yt-dlp -J`. Ignore les champs inconnus.
    public static func parse(json data: Data) throws -> MediaInfo {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MediaVaultError.unreadableInfo
        }
        func string(_ key: String) -> String? {
            (object[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        func number(_ key: String) -> Double? {
            if let value = object[key] as? Double { return value }
            if let value = object[key] as? Int { return Double(value) }
            return nil
        }
        let type = string("_type") ?? "video"
        let entries = object["entries"] as? [Any]
        var thumbnail = string("thumbnail").flatMap(URL.init(string:))
        if thumbnail == nil, let list = object["thumbnails"] as? [[String: Any]],
           let last = list.last?["url"] as? String {
            thumbnail = URL(string: last)
        }
        let title = string("title") ?? string("fulltitle") ?? string("id") ?? "Sans titre"
        return MediaInfo(
            title: TitleCleaner.tidy(title),
            uploader: string("uploader") ?? string("channel") ?? string("creator"),
            duration: number("duration"),
            thumbnail: thumbnail,
            width: number("width").map(Int.init),
            height: number("height").map(Int.init),
            webpageURL: string("webpage_url").flatMap(URL.init(string:)),
            extractor: string("extractor_key") ?? string("extractor"),
            isPlaylist: type == "playlist" || entries != nil,
            entryCount: entries?.count ?? number("playlist_count").map(Int.init)
        )
    }
}

public enum MediaVaultError: LocalizedError, Equatable {
    case unreadableInfo
    case toolMissing(String)
    case failed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unreadableInfo: return "Les informations de ce lien sont illisibles."
        case .toolMissing(let name): return "L'outil « \(name) » est introuvable."
        case .failed(let message): return message
        case .cancelled: return "Annulé."
        }
    }
}

public enum Format {
    /// « 3:05 », « 1:02:09 ».
    public static func duration(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    /// « 79,6 Mo », en unités décimales comme le Finder.
    public static func size(_ bytes: Int64) -> String {
        // Écrit à la main pour garder « Mo » et la virgule quelle que soit la langue du système.
        let units = ["octets", "Ko", "Mo", "Go", "To"]
        var value = Double(max(0, bytes))
        var index = 0
        while value >= 1000, index < units.count - 1 {
            value /= 1000
            index += 1
        }
        if index == 0 { return "\(Int(value)) octets" }
        let text = String(format: value >= 100 ? "%.0f" : "%.1f", value).replacingOccurrences(of: ".", with: ",")
        return "\(text) \(units[index])"
    }

    /// Lit « 1:30 », « 01:02:03 » ou « 90 » en secondes.
    public static func seconds(from text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
            .split(separator: ":")
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }
}
