import Foundation

public enum DownloadKind: String, Codable, Sendable {
    case video, audio
}

/// Extrait à couper, en secondes.
public struct ClipRange: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var isValid: Bool { start >= 0 && end > start }
}

public struct DownloadRequest: Hashable, Sendable {
    public var url: URL
    public var kind: DownloadKind
    public var clip: ClipRange?
    public var maxHeight: Int
    public var audioFormat: String

    public init(url: URL, kind: DownloadKind, clip: ClipRange? = nil, maxHeight: Int = 1080, audioFormat: String = "mp3") {
        self.url = url
        self.kind = kind
        self.clip = clip
        self.maxHeight = maxHeight
        self.audioFormat = audioFormat
    }
}

public enum Commands {
    /// Préfixe de la ligne où yt-dlp écrit le chemin du fichier final.
    public static let pathMarker = "MVPATH:"

    public static func infoArguments(for url: URL) -> [String] {
        ["-J", "--no-playlist", "--no-warnings", "--socket-timeout", "20", url.absoluteString]
    }

    public static func downloadArguments(
        for request: DownloadRequest,
        outputDirectory: URL,
        ffmpegDirectory: URL?
    ) -> [String] {
        var arguments = [
            "--no-playlist", "--newline", "--no-warnings", "--no-mtime",
            "--socket-timeout", "20", "--retries", "3",
            "-P", outputDirectory.path,
            "-o", request.clip == nil
                ? "%(title).140B [%(id)s].%(ext)s"
                : "%(title).130B (extrait) [%(id)s].%(ext)s",
            "--print", "after_move:\(pathMarker)%(filepath)s",
            "--no-simulate",
            // « --print » rend yt-dlp silencieux : on redemande la progression.
            "--progress",
        ]
        if let ffmpegDirectory {
            arguments += ["--ffmpeg-location", ffmpegDirectory.path]
        }
        switch request.kind {
        case .video:
            let height = request.maxHeight
            // H.264 + AAC d'abord : lisible partout, y compris QuickTime et iMovie.
            arguments += [
                "-f", "bv*[height<=\(height)][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=\(height)]+ba/b[height<=\(height)]/b",
                "--merge-output-format", "mp4",
            ]
        case .audio:
            arguments += ["-x", "--audio-format", request.audioFormat, "--audio-quality", "0"]
        }
        if let clip = request.clip, clip.isValid {
            arguments += [
                "--download-sections", "*\(timestamp(clip.start))-\(timestamp(clip.end))",
                "--force-keyframes-at-cuts",
            ]
        }
        arguments.append(request.url.absoluteString)
        return arguments
    }

    /// Extraire l'audio d'un fichier local en MP3.
    public static func extractAudioArguments(input: URL, output: URL) -> [String] {
        ["-hide_banner", "-nostdin", "-y", "-i", input.path, "-vn",
         "-codec:a", "libmp3lame", "-q:a", "2", "-progress", "pipe:1", "-nostats", output.path]
    }

    /// Convertir un fichier local en MP4 (H.264 + AAC).
    public static func convertToMP4Arguments(input: URL, output: URL) -> [String] {
        ["-hide_banner", "-nostdin", "-y", "-i", input.path,
         "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p",
         "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
         "-progress", "pipe:1", "-nostats", output.path]
    }

    static func timestamp(_ seconds: Double) -> String {
        String(format: "%.2f", max(0, seconds))
    }
}

/// Lit la progression écrite par yt-dlp et ffmpeg.
public enum ProgressParser {
    public enum Event: Equatable {
        case progress(Double)
        case phase(String)
        case finalPath(String)
    }

    public static func parseYtdlp(_ line: String) -> Event? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(Commands.pathMarker) {
            return .finalPath(String(trimmed.dropFirst(Commands.pathMarker.count)))
        }
        if trimmed.hasPrefix("[download]"),
           let match = trimmed.range(of: #"(\d{1,3}(?:\.\d+)?)%"#, options: .regularExpression) {
            let number = trimmed[match].dropLast()
            if let value = Double(number) { return .progress(min(1, max(0, value / 100))) }
        }
        if trimmed.hasPrefix("[Merger]") { return .phase("Assemblage de la vidéo…") }
        if trimmed.hasPrefix("[ExtractAudio]") { return .phase("Conversion de l'audio…") }
        if trimmed.hasPrefix("[VideoConvertor]") || trimmed.hasPrefix("[FixupM3u8]") {
            return .phase("Finalisation…")
        }
        return nil
    }

    /// `-progress pipe:1` écrit `out_time_us=12345678` (ou `out_time_ms`, en microsecondes aussi).
    public static func parseFFmpeg(_ line: String, totalDuration: Double?) -> Event? {
        guard let totalDuration, totalDuration > 0 else { return nil }
        for key in ["out_time_us=", "out_time_ms="] where line.hasPrefix(key) {
            guard let micro = Double(line.dropFirst(key.count)) else { return nil }
            return .progress(min(1, max(0, micro / 1_000_000 / totalDuration)))
        }
        return nil
    }
}
