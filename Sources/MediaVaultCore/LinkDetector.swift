import Foundation

/// Plateforme reconnue à partir d'un lien collé.
public enum Platform: String, Codable, CaseIterable, Sendable {
    case youtube, tiktok, instagram, x, soundcloud, vimeo, twitch, facebook, other, local

    public var label: String {
        switch self {
        case .youtube: return "YouTube"
        case .tiktok: return "TikTok"
        case .instagram: return "Instagram"
        case .x: return "X"
        case .soundcloud: return "SoundCloud"
        case .vimeo: return "Vimeo"
        case .twitch: return "Twitch"
        case .facebook: return "Facebook"
        case .other: return "Web"
        case .local: return "Fichier"
        }
    }

    public static func detect(host: String) -> Platform {
        let host = host.lowercased()
        func matches(_ domains: String...) -> Bool {
            domains.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        if matches("youtube.com", "youtu.be", "youtube-nocookie.com") { return .youtube }
        if matches("tiktok.com") { return .tiktok }
        if matches("instagram.com") { return .instagram }
        if matches("x.com", "twitter.com") { return .x }
        if matches("soundcloud.com") { return .soundcloud }
        if matches("vimeo.com") { return .vimeo }
        if matches("twitch.tv") { return .twitch }
        if matches("facebook.com", "fb.watch") { return .facebook }
        return .other
    }
}

/// Un lien prêt à être téléchargé, nettoyé de ses paramètres de suivi.
public struct DetectedLink: Hashable, Sendable {
    public let url: URL
    public let platform: Platform
}

public enum LinkDetector {
    /// Paramètres de suivi retirés des liens (ils n'influencent pas le contenu).
    static let trackingParameters: Set<String> = [
        "si", "feature", "pp", "_r", "_t", "is_from_webapp", "sender_device",
        "igsh", "igshid", "utm_source", "utm_medium", "utm_campaign",
        "utm_term", "utm_content", "fbclid", "gclid", "ref", "ref_src",
    ]

    /// Extrait tous les liens http(s) d'un texte collé (un ou plusieurs par ligne),
    /// sans doublons et dans l'ordre d'apparition.
    public static func links(in text: String) -> [DetectedLink] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        // Si un champ d'une ligne a collé les liens bout à bout, on les sépare.
        let text = text.replacingOccurrences(
            of: #"(?<=\S)(https?://)"#, with: " $1", options: [.regularExpression, .caseInsensitive]
        )
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<URL>()
        var result: [DetectedLink] = []
        for match in detector.matches(in: text, options: [], range: range) {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host, !host.isEmpty
            else { continue }
            let cleaned = clean(url)
            if seen.insert(cleaned).inserted {
                result.append(DetectedLink(url: cleaned, platform: Platform.detect(host: host)))
            }
        }
        return result
    }

    /// Retire les paramètres de suivi, en gardant ceux qui désignent le contenu
    /// (par exemple `v=` sur YouTube ou `t=` pour un horodatage).
    public static func clean(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let kept = (components.queryItems ?? []).filter { !trackingParameters.contains($0.name.lowercased()) }
        components.queryItems = kept.isEmpty ? nil : kept
        components.fragment = nil
        return components.url ?? url
    }
}
