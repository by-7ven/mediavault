import Foundation

/// Transforme les noms de fichiers techniques en titres lisibles.
///
/// « Ben_L_Oncle_Soul_-_Soulman-99DF7997.webm » devient « Ben L Oncle Soul - Soulman ».
public enum TitleCleaner {
    public static func title(fromFilename filename: String) -> String {
        var name = (filename as NSString).deletingPathExtension
        // Format intermédiaire de yt-dlp : « .f616 ».
        name = name.replacingOccurrences(of: #"\.f\d{2,4}$"#, with: "", options: .regularExpression)
        // Identifiant hexadécimal ajouté en fin de nom par certains outils : « -99DF7997 ».
        name = name.replacingOccurrences(of: #"-[0-9A-F]{8}$"#, with: "", options: .regularExpression)
        // Identifiant ajouté par cette version : « [dQw4w9WgXcQ] ».
        name = name.replacingOccurrences(of: #"\s*\[[A-Za-z0-9_-]{6,}\]$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "_", with: " ")
        return tidy(name)
    }

    /// Espaces en trop, « ... » finaux tronqués et mot-dièse de début.
    public static func tidy(_ text: String) -> String {
        var value = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("...") { value = String(value.dropLast(3)) + "…" }
        return value.isEmpty ? "Sans titre" : value
    }

    /// Nom de fichier sûr pour macOS (sans « / » ni « : »), limité en longueur.
    public static func safeFilename(_ title: String, limit: Int = 120) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\\0").union(.controlCharacters)
        var value = title.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
        value = tidy(value)
        if value.hasPrefix(".") { value = "_" + value.dropFirst() }
        if value.count > limit { value = String(value.prefix(limit)).trimmingCharacters(in: .whitespaces) }
        return value
    }
}
