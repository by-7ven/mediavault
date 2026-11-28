import Foundation
import Testing
@testable import MediaVaultCore

@Suite struct LinkDetectorTests {
    @Test func findsSeveralLinksAndRemovesTracking() {
        let text = """
        https://youtu.be/dQw4w9WgXcQ?si=abc123
        regarde ça https://www.tiktok.com/@compte/video/7537?_r=1&_t=ZG-9 et
        https://www.youtube.com/watch?v=dQw4w9WgXcQ&feature=share&t=42
        https://youtu.be/dQw4w9WgXcQ?si=autre
        """
        let links = LinkDetector.links(in: text)
        #expect(links.map(\.url.absoluteString) == [
            "https://youtu.be/dQw4w9WgXcQ",
            "https://www.tiktok.com/@compte/video/7537",
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42",
        ])
        #expect(links.map(\.platform) == [.youtube, .tiktok, .youtube])
    }

    @Test func separatesLinksPastedEndToEnd() {
        let links = LinkDetector.links(in: "https://youtu.be/aaahttps://www.tiktok.com/@a/video/1")
        #expect(links.map(\.url.absoluteString) == ["https://youtu.be/aaa", "https://www.tiktok.com/@a/video/1"])
    }

    @Test func ignoresNonWebLinks() {
        #expect(LinkDetector.links(in: "file:///etc/passwd mailto:a@b.c rien ici").isEmpty)
    }

    @Test func recognisesPlatforms() {
        #expect(Platform.detect(host: "m.soundcloud.com") == .soundcloud)
        #expect(Platform.detect(host: "x.com") == .x)
        #expect(Platform.detect(host: "notyoutube.com") == .other)
    }
}

@Suite struct TitleAndFormatTests {
    @Test func cleansLegacyFilenames() {
        #expect(TitleCleaner.title(fromFilename: "Le_Groupe_-_Titre-99DF7997.webm") == "Le Groupe - Titre")
        #expect(TitleCleaner.title(fromFilename: "Artiste_-_Chanson_Official_Video-DD31259D.f616.mp4") == "Artiste - Chanson Official Video")
        #expect(TitleCleaner.title(fromFilename: "Titre [dQw4w9WgXcQ].mp4") == "Titre")
        #expect(TitleCleaner.title(fromFilename: "Un_concert_tres_long_titre_coupe...-3883E563.mp4") == "Un concert tres long titre coupe…")
    }

    @Test func safeFilenames() {
        #expect(TitleCleaner.safeFilename("AC/DC: Live") == "AC-DC- Live")
        #expect(TitleCleaner.safeFilename(".cache") == "_cache")
    }

    @Test func durationsAndTimestamps() {
        #expect(Format.duration(185) == "3:05")
        #expect(Format.duration(3729) == "1:02:09")
        #expect(Format.duration(nil) == nil)
        #expect(Format.seconds(from: "1:30") == 90)
        #expect(Format.seconds(from: "01:02:03") == 3723)
        #expect(Format.seconds(from: "42,5") == 42.5)
        #expect(Format.seconds(from: "abc") == nil)
    }
}

@Suite struct CommandTests {
    let output = URL(fileURLWithPath: "/tmp/out")

    @Test func videoDownloadPrefersH264AndPrintsFinalPath() {
        let request = DownloadRequest(url: URL(string: "https://youtu.be/x")!, kind: .video)
        let args = Commands.downloadArguments(for: request, outputDirectory: output, ffmpegDirectory: URL(fileURLWithPath: "/opt/homebrew/bin"))
        #expect(args.contains("--merge-output-format"))
        #expect(args.contains { $0.contains("vcodec^=avc1") && $0.contains("height<=1080") })
        #expect(args.contains("after_move:MVPATH:%(filepath)s"))
        #expect(args.contains("--progress"))
        #expect(args.contains("--no-playlist"))
        #expect(args.last == "https://youtu.be/x")
        #expect(!args.contains("--download-sections"))
    }

    @Test func audioClipUsesSections() {
        let request = DownloadRequest(url: URL(string: "https://youtu.be/x")!, kind: .audio, clip: ClipRange(start: 30, end: 60))
        let args = Commands.downloadArguments(for: request, outputDirectory: output, ffmpegDirectory: nil)
        #expect(args.contains("-x"))
        #expect(args.contains("*30.00-60.00"))
        #expect(args.contains { $0.contains("(extrait)") })
        #expect(!args.contains("--ffmpeg-location"))
    }

    @Test func invalidClipIsIgnored() {
        let request = DownloadRequest(url: URL(string: "https://youtu.be/x")!, kind: .video, clip: ClipRange(start: 60, end: 30))
        #expect(!Commands.downloadArguments(for: request, outputDirectory: output, ffmpegDirectory: nil).contains("--download-sections"))
    }

    @Test func parsesProgress() {
        #expect(ProgressParser.parseYtdlp("[download]  42.3% of   12.00MiB at  2.00MiB/s ETA 00:05") == .progress(0.423))
        #expect(ProgressParser.parseYtdlp("[Merger] Merging formats into \"x.mp4\"") == .phase("Assemblage de la vidéo…"))
        #expect(ProgressParser.parseYtdlp("MVPATH:/tmp/out/Titre [x].mp4") == .finalPath("/tmp/out/Titre [x].mp4"))
        #expect(ProgressParser.parseYtdlp("[youtube] Extracting URL") == nil)
        #expect(ProgressParser.parseFFmpeg("out_time_us=5000000", totalDuration: 10) == .progress(0.5))
        #expect(ProgressParser.parseFFmpeg("out_time_us=5000000", totalDuration: nil) == nil)
    }
}

@Suite struct MediaInfoTests {
    @Test func parsesYtdlpJSON() throws {
        let json = """
        {"_type":"video","id":"x","title":"  Chanson   (Official Video) ","uploader":"Artiste","duration":185.4,
         "thumbnails":[{"url":"https://i.ytimg.com/a.jpg"},{"url":"https://i.ytimg.com/b.jpg"}],
         "width":1920,"height":1080,"webpage_url":"https://www.youtube.com/watch?v=x","extractor_key":"Youtube"}
        """
        let info = try MediaInfo.parse(json: Data(json.utf8))
        #expect(info.title == "Chanson (Official Video)")
        #expect(info.uploader == "Artiste")
        #expect(info.thumbnail?.absoluteString == "https://i.ytimg.com/b.jpg")
        #expect(info.height == 1080)
        #expect(!info.isPlaylist)
    }

    @Test func detectsPlaylists() throws {
        let info = try MediaInfo.parse(json: Data(#"{"_type":"playlist","title":"Mix","entries":[{},{},{}]}"#.utf8))
        #expect(info.isPlaylist)
        #expect(info.entryCount == 3)
    }
}

@Suite struct LibraryTests {
    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func scansFilesAndImportsLegacySources() throws {
        let root = try tempDir()
        let downloads = root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let video = downloads.appendingPathComponent("Le_Groupe_-_Titre-99DF7997.webm")
        try Data("v".utf8).write(to: video)
        try Data("p".utf8).write(to: downloads.appendingPathComponent("en-cours.mp4.part"))
        try Data("a".utf8).write(to: root.appendingPathComponent("Audios-x.mp3"))
        let legacy = root.appendingPathComponent("legacy.json")
        let legacyJSON = """
        [{"urlPath":"\(video.path)","source":"https://youtu.be/abc?si=zz","createdAt":"2026-11-23T21:03:57Z","isFavorite":true}]
        """
        try Data(legacyJSON.utf8).write(to: legacy)

        let store = LibraryStore(root: root, metadataFile: root.appendingPathComponent(".meta/index.json"), legacyFile: legacy)
        let items = store.scan()
        #expect(items.count == 2)
        let titre = try #require(items.first { $0.kind == .video })
        #expect(titre.title == "Le Groupe - Titre")
        #expect(titre.source?.absoluteString == "https://youtu.be/abc")
        #expect(titre.platform == .youtube)
        #expect(titre.favorite)
        #expect(items.contains { $0.kind == .audio && $0.platform == .local })
        // L'ancien fichier n'est pas modifié.
        #expect(try String(contentsOf: legacy, encoding: .utf8) == legacyJSON)
    }

    @Test func recordsMetadataAndTrashes() throws {
        let root = try tempDir()
        let file = root.appendingPathComponent("clip.mp4")
        try Data("v".utf8).write(to: file)
        let meta = root.appendingPathComponent(".meta/index.json")
        let store = LibraryStore(root: root, metadataFile: meta)
        store.record(file.path, ItemMetadata(title: "Mon clip", source: URL(string: "https://www.tiktok.com/@a/video/1")))
        let reopened = LibraryStore(root: root, metadataFile: meta)
        let item = try #require(reopened.scan().first)
        #expect(item.title == "Mon clip")
        #expect(item.platform == .tiktok)
        try reopened.trash(file.path)
        #expect(reopened.scan().isEmpty)
    }
}

@Suite struct UpdateCheckTests {
    @Test func comparesDateVersions() {
        #expect(UpdateCheck.isNewer("2026.12.01", than: "2026.11.23"))
        #expect(UpdateCheck.isNewer("2026.11.23.1", than: "2026.11.23"))
        #expect(!UpdateCheck.isNewer("2026.11.23", than: "2026.11.23"))
        #expect(!UpdateCheck.isNewer("2026.08.19", than: "2026.11.23"))
    }

    @Test func readsGitHubTag() {
        #expect(UpdateCheck.latestVersion(fromGitHubJSON: Data(#"{"tag_name":"2026.12.01","name":"yt-dlp 2026.12.01"}"#.utf8)) == "2026.12.01")
        #expect(UpdateCheck.latestVersion(fromGitHubJSON: Data("pas du json".utf8)) == nil)
    }
}
