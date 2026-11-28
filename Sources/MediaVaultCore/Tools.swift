import Foundation

/// Emplacement des outils externes utilisés par MediaVault.
public struct ToolPaths: Equatable, Sendable {
    public var ytdlp: URL
    public var ffmpeg: URL?
    public var ffprobe: URL?

    public init(ytdlp: URL, ffmpeg: URL?, ffprobe: URL?) {
        self.ytdlp = ytdlp
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
    }
}

public enum Tools {
    /// Dossier de données de l'app : `~/Library/Application Support/MediaVault/v2`.
    /// `MEDIAVAULT_SUPPORT_DIR` permet de lancer l'app sur des données séparées (démo, tests).
    public static func supportDirectory(fileManager: FileManager = .default) -> URL {
        if let custom = ProcessInfo.processInfo.environment["MEDIAVAULT_SUPPORT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("MediaVault/v2", isDirectory: true)
    }

    /// Copie de yt-dlp que l'app peut mettre à jour (le bundle signé ne doit pas changer).
    public static func updatableYtdlp(in support: URL) -> URL {
        support.appendingPathComponent("bin/yt-dlp")
    }

    /// Cherche les outils, du plus récent au plus sûr :
    /// - yt-dlp : copie mise à jour, puis celle du bundle, puis Homebrew ;
    /// - ffmpeg : Homebrew (natif Apple Silicon) d'abord, puis celui du bundle.
    public static func locate(
        bundleResources: URL?,
        support: URL,
        fileManager: FileManager = .default
    ) -> ToolPaths? {
        func executable(_ url: URL?) -> URL? {
            guard let url, fileManager.isExecutableFile(atPath: url.path) else { return nil }
            return url
        }
        let homebrew = [URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
        let ytdlpCandidates = [updatableYtdlp(in: support), bundleResources?.appendingPathComponent("yt-dlp")]
            + homebrew.map { $0.appendingPathComponent("yt-dlp") }
        guard let ytdlp = ytdlpCandidates.lazy.compactMap(executable).first else { return nil }
        func tool(_ name: String) -> URL? {
            let candidates = [homebrew[0].appendingPathComponent(name), bundleResources?.appendingPathComponent(name),
                              homebrew[1].appendingPathComponent(name)]
            return candidates.lazy.compactMap(executable).first
        }
        return ToolPaths(ytdlp: ytdlp, ffmpeg: tool("ffmpeg"), ffprobe: tool("ffprobe"))
    }
}
