import Foundation

/// Compare la version installée de yt-dlp à la dernière publiée sur GitHub.
public enum UpdateCheck {
    /// Page publique des versions de yt-dlp (aucune donnée personnelle envoyée).
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!

    /// Lit `tag_name` dans la réponse de l'API GitHub (« 2026.12.01 »).
    public static func latestVersion(fromGitHubJSON data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String
        else { return nil }
        let version = tag.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        return version.isEmpty ? nil : version
    }

    /// Vrai si `remote` est plus récente que `local` (« 2026.11.23 » < « 2026.12.01 » < « 2026.12.01.1 »).
    public static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ version: String) -> [Int] {
            version.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        let (a, b) = (parts(remote), parts(local))
        for index in 0..<max(a.count, b.count) {
            let (x, y) = (index < a.count ? a[index] : 0, index < b.count ? b[index] : 0)
            if x != y { return x > y }
        }
        return false
    }
}
