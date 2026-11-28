import AppKit
import Foundation
import MediaVaultCore
import SwiftUI

enum SidebarItem: Hashable {
    case new
    case queue
    case library(MediaKind?)
    case favorites
}

/// Un élément de la file d'attente : un téléchargement ou une conversion.
struct Job: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case running
        case finished
        case failed(String)
        case cancelled

        var isActive: Bool { self == .waiting || self == .running }
    }

    enum Work: Equatable {
        case download(DownloadRequest)
        case extractAudio(URL)
        case convertToMP4(URL)
    }

    let id = UUID()
    var work: Work
    var title: String
    var platform: Platform
    var thumbnail: URL?
    var duration: Double?
    var status: Status = .waiting
    var progress: Double?
    var phase: String = "En attente"
    var output: URL?

    var detail: String {
        switch work {
        case .download(let request):
            let kind = request.kind == .video ? "Vidéo MP4" : "Audio \(request.audioFormat.uppercased())"
            if let clip = request.clip, let start = Format.duration(clip.start), let end = Format.duration(clip.end) {
                return "\(kind) · extrait \(start) → \(end)"
            }
            return kind
        case .extractAudio: return "Audio MP3 depuis un fichier"
        case .convertToMP4: return "Conversion en MP4"
        }
    }
}

enum PreviewState: Equatable {
    case idle
    case loading
    case ready(MediaInfo)
    case failed(String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var selection: SidebarItem? = .new
    @Published var input = "" { didSet { inputChanged() } }
    @Published private(set) var links: [DetectedLink] = []
    @Published private(set) var preview: PreviewState = .idle
    @Published var droppedFiles: [URL] = []
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var tools: ToolPaths?
    @Published private(set) var ytdlpVersion: String?
    @Published private(set) var ytdlpUpdate: YtdlpUpdateState = .unknown
    @Published var clipboardSuggestion: [DetectedLink] = []
    @Published var searchText = ""

    @AppStorage("libraryPath") var libraryPath = AppModel.defaultLibrary.path
    @AppStorage("maxHeight") var maxHeight = 1080
    @AppStorage("audioFormat") var audioFormat = "mp3"

    static let defaultLibrary = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MediaVault Library", isDirectory: true)

    private(set) var library: LibraryStore
    private var runners: [UUID: ProcessRunner] = [:]
    private var previewTask: Task<Void, Never>?
    private var infoCache: [URL: MediaInfo] = [:]
    private var lastUpdateCheck: Date?
    private let maxParallel = 2

    init() {
        let support = Tools.supportDirectory()
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MEDIAVAULT_LIBRARY_DIR"]
            ?? UserDefaults.standard.string(forKey: "libraryPath") ?? AppModel.defaultLibrary.path)
        let legacy = support.deletingLastPathComponent().appendingPathComponent("library.json")
        library = LibraryStore(root: root, metadataFile: support.appendingPathComponent("library.json"), legacyFile: legacy)
        tools = Tools.locate(bundleResources: Bundle.main.resourceURL, support: support)
        ThumbnailCache.shared.ffmpeg = tools?.ffmpeg
        refreshLibrary()
        Task {
            await loadYtdlpVersion()
            await checkForYtdlpUpdate()
        }
    }

    // MARK: - Bibliothèque

    func refreshLibrary() {
        let store = library
        Task.detached(priority: .userInitiated) {
            let scanned = store.scan()
            await MainActor.run { self.items = scanned }
        }
    }

    func changeLibraryFolder(to url: URL) {
        libraryPath = url.path
        let support = Tools.supportDirectory()
        library = LibraryStore(root: url, metadataFile: support.appendingPathComponent("library.json"))
        refreshLibrary()
    }

    func filteredItems(for selection: SidebarItem?) -> [MediaItem] {
        var result = items
        switch selection {
        case .library(let kind?): result = result.filter { $0.kind == kind }
        case .favorites: result = result.filter(\.favorite)
        default: break
        }
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            result = result.filter {
                $0.title.lowercased().contains(query) || $0.platform.label.lowercased().contains(query)
            }
        }
        return result
    }

    func toggleFavorite(_ item: MediaItem) {
        library.setFavorite(item.path, !item.favorite)
        refreshLibrary()
    }

    func trash(_ item: MediaItem) {
        do {
            try library.trash(item.path)
        } catch {
            NSSound.beep()
        }
        refreshLibrary()
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copySource(_ item: MediaItem) {
        guard let source = item.source else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(source.absoluteString, forType: .string)
    }

    // MARK: - Champ « colle un lien »

    func pasteFromClipboard() {
        if let text = NSPasteboard.general.string(forType: .string) {
            input = text
        }
    }

    /// Propose le lien déjà copié, sans le coller tout seul.
    func checkClipboard() {
        guard input.isEmpty, let text = NSPasteboard.general.string(forType: .string) else {
            clipboardSuggestion = []
            return
        }
        clipboardSuggestion = LinkDetector.links(in: text)
    }

    private func inputChanged() {
        let found = LinkDetector.links(in: input)
        guard found != links else { return }
        links = found
        if !found.isEmpty { droppedFiles = []; clipboardSuggestion = [] }
        previewTask?.cancel()
        guard found.count == 1, let link = found.first else {
            preview = .idle
            return
        }
        if let cached = infoCache[link.url] {
            preview = .ready(cached)
            return
        }
        preview = .loading
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.fetchInfo(link.url)
                guard !Task.isCancelled else { return }
                self.infoCache[link.url] = info
                self.preview = .ready(info)
            } catch is CancellationError {
            } catch MediaVaultError.cancelled {
            } catch {
                guard !Task.isCancelled else { return }
                self.preview = .failed(Self.explain(error))
            }
        }
    }

    func fetchInfo(_ url: URL) async throws -> MediaInfo {
        guard let tools else { throw MediaVaultError.toolMissing("yt-dlp") }
        let result = try await ProcessRunner().run(tools.ytdlp, arguments: Commands.infoArguments(for: url), collectOutput: true)
        guard result.status == 0 else { throw MediaVaultError.failed(result.errorTail) }
        return try MediaInfo.parse(json: result.output)
    }

    func clearInput() {
        input = ""
        droppedFiles = []
    }

    // MARK: - File d'attente

    func download(_ kind: DownloadKind, clip: ClipRange? = nil) {
        for link in links {
            let info = infoCache[link.url]
            let request = DownloadRequest(url: link.url, kind: kind, clip: clip,
                                          maxHeight: maxHeight, audioFormat: audioFormat)
            jobs.append(Job(
                work: .download(request),
                title: info?.title ?? link.url.absoluteString,
                platform: link.platform,
                thumbnail: info?.thumbnail,
                duration: info?.duration
            ))
        }
        clearInput()
        pump()
    }

    func process(files: [URL], work: (URL) -> Job.Work) {
        for file in files {
            jobs.append(Job(work: work(file), title: TitleCleaner.title(fromFilename: file.lastPathComponent), platform: .local))
        }
        clearInput()
        pump()
    }

    var activeJobCount: Int { jobs.filter { $0.status.isActive }.count }

    func cancel(_ job: Job) {
        runners[job.id]?.cancel()
        update(job.id) { if $0.status == .waiting { $0.status = .cancelled; $0.phase = "Annulé" } }
    }

    func retry(_ job: Job) {
        update(job.id) {
            $0.status = .waiting
            $0.progress = nil
            $0.phase = "En attente"
        }
        pump()
    }

    func clearFinished() {
        jobs.removeAll { !$0.status.isActive }
    }

    private func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    /// Démarre les éléments en attente, deux à la fois au maximum.
    private func pump() {
        for job in jobs where job.status == .waiting {
            guard runners.count < maxParallel else { break }
            start(job)
        }
    }

    private func start(_ job: Job) {
        let runner = ProcessRunner()
        runners[job.id] = runner
        update(job.id) {
            $0.status = .running
            $0.phase = "Démarrage…"
        }
        Task {
            do {
                let output = try await execute(job, runner: runner)
                update(job.id) {
                    $0.status = .finished
                    $0.progress = 1
                    $0.phase = "Terminé"
                    $0.output = output
                }
            } catch MediaVaultError.cancelled {
                update(job.id) { $0.status = .cancelled; $0.phase = "Annulé" }
            } catch {
                update(job.id) {
                    $0.status = .failed(Self.explain(error))
                    $0.phase = "Échec"
                }
            }
            runners[job.id] = nil
            refreshLibrary()
            pump()
        }
    }

    private func execute(_ job: Job, runner: ProcessRunner) async throws -> URL? {
        guard let tools else { throw MediaVaultError.toolMissing("yt-dlp") }
        let id = job.id
        var job = job
        switch job.work {
        case .download(let request):
            // Liens collés en lot : on lit titre et miniature juste avant de commencer.
            if job.thumbnail == nil {
                update(id) { $0.phase = "Lecture du lien…" }
                if let info = try? await fetchInfo(request.url) {
                    infoCache[request.url] = info
                    update(id) {
                        $0.title = info.title
                        $0.thumbnail = info.thumbnail
                        $0.duration = info.duration
                    }
                    job.title = info.title
                    job.duration = info.duration
                }
            }
            let kind: MediaKind = request.kind == .video ? .video : .audio
            let folder = library.folder(for: kind)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let finalPath = PathBox()
            let arguments = Commands.downloadArguments(
                for: request, outputDirectory: folder,
                ffmpegDirectory: tools.ffmpeg?.deletingLastPathComponent()
            )
            let result = try await runner.run(tools.ytdlp, arguments: arguments) { [weak self] line in
                guard let event = ProgressParser.parseYtdlp(line) else { return }
                if case .finalPath(let path) = event { finalPath.value = path }
                Task { @MainActor in self?.apply(event, to: id) }
            }
            guard result.status == 0 else { throw MediaVaultError.failed(result.errorTail) }
            guard let path = finalPath.value else { return nil }
            library.record(path, ItemMetadata(
                title: job.title.hasPrefix("http") ? nil : job.title,
                source: request.url,
                platform: job.platform,
                addedAt: Date(),
                duration: request.clip.map { $0.end - $0.start } ?? job.duration,
                thumbnail: infoCache[request.url]?.thumbnail ?? job.thumbnail
            ))
            return URL(fileURLWithPath: path)

        case .extractAudio(let input), .convertToMP4(let input):
            guard let ffmpeg = tools.ffmpeg else { throw MediaVaultError.toolMissing("ffmpeg") }
            let isAudio: Bool = { if case .extractAudio = job.work { return true } else { return false } }()
            let kind: MediaKind = isAudio ? .audio : .video
            let folder = library.folder(for: kind)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let base = TitleCleaner.safeFilename(TitleCleaner.title(fromFilename: input.lastPathComponent))
            let output = uniqueURL(in: folder, name: base, ext: isAudio ? "mp3" : "mp4")
            let duration = await probeDuration(input)
            let arguments = isAudio
                ? Commands.extractAudioArguments(input: input, output: output)
                : Commands.convertToMP4Arguments(input: input, output: output)
            update(id) { $0.phase = isAudio ? "Extraction de l'audio…" : "Conversion…" }
            let result = try await runner.run(ffmpeg, arguments: arguments) { [weak self] line in
                guard let event = ProgressParser.parseFFmpeg(line, totalDuration: duration) else { return }
                Task { @MainActor in self?.apply(event, to: id) }
            }
            guard result.status == 0 else { throw MediaVaultError.failed(result.errorTail) }
            library.record(output.path, ItemMetadata(title: job.title, platform: .local, addedAt: Date(), duration: duration))
            return output
        }
    }

    private func apply(_ event: ProgressParser.Event, to id: UUID) {
        update(id) { job in
            switch event {
            case .progress(let value):
                job.progress = value
                job.phase = "Téléchargement… \(Int(value * 100)) %"
                if case .extractAudio = job.work { job.phase = "Extraction… \(Int(value * 100)) %" }
                if case .convertToMP4 = job.work { job.phase = "Conversion… \(Int(value * 100)) %" }
            case .phase(let text):
                job.phase = text
            case .finalPath:
                break
            }
        }
    }

    private func probeDuration(_ file: URL) async -> Double? {
        guard let ffprobe = tools?.ffprobe else { return nil }
        let result = try? await ProcessRunner().run(
            ffprobe,
            arguments: ["-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1:nk=1", file.path],
            collectOutput: true
        )
        return result.flatMap { String(data: $0.output, encoding: .utf8) }
            .flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private func uniqueURL(in folder: URL, name: String, ext: String) -> URL {
        var candidate = folder.appendingPathComponent("\(name).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(name) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    // MARK: - yt-dlp

    func loadYtdlpVersion() async {
        guard let tools else { return }
        let result = try? await ProcessRunner().run(tools.ytdlp, arguments: ["--version"], collectOutput: true)
        ytdlpVersion = result.flatMap { String(data: $0.output, encoding: .utf8) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Demande à GitHub la dernière version de yt-dlp, au plus une fois toutes les 6 heures.
    func checkForYtdlpUpdate(force: Bool = false) async {
        guard let local = ytdlpVersion else { return }
        if !force, let last = lastUpdateCheck, Date().timeIntervalSince(last) < 6 * 3600 { return }
        if case .installing = ytdlpUpdate { return }
        ytdlpUpdate = .checking
        var request = URLRequest(url: UpdateCheck.latestReleaseURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MediaVault", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = UpdateCheck.latestVersion(fromGitHubJSON: data)
        else {
            // Hors ligne ou limite GitHub atteinte : on n'affiche rien d'alarmant.
            ytdlpUpdate = .unknown
            return
        }
        lastUpdateCheck = Date()
        ytdlpUpdate = UpdateCheck.isNewer(latest, than: local) ? .available(latest) : .upToDate
    }

    /// Installe la mise à jour : copie de yt-dlp hors du bundle signé (qui reste intact), puis `yt-dlp -U`.
    func installYtdlpUpdate() {
        guard let current = tools?.ytdlp else { return }
        if case .installing = ytdlpUpdate { return }
        ytdlpUpdate = .installing
        Task {
            let support = Tools.supportDirectory()
            let target = Tools.updatableYtdlp(in: support)
            do {
                if current != target {
                    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: target.path) {
                        try FileManager.default.removeItem(at: target)
                    }
                    try FileManager.default.copyItem(at: current, to: target)
                }
                let result = try await ProcessRunner().run(target, arguments: ["-U"], collectOutput: true)
                tools = Tools.locate(bundleResources: Bundle.main.resourceURL, support: support)
                await loadYtdlpVersion()
                if result.status == 0 {
                    ytdlpUpdate = .justUpdated
                } else {
                    ytdlpUpdate = .failed("L'installation a échoué. Réessaie plus tard.")
                }
            } catch {
                ytdlpUpdate = .failed("L'installation a échoué : \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Messages

    static func explain(_ error: Error) -> String {
        let raw = (error as? MediaVaultError)?.errorDescription ?? error.localizedDescription
        let lower = raw.lowercased()
        if lower.contains("private") || lower.contains("login") || lower.contains("sign in") {
            return "Ce contenu est privé ou demande une connexion."
        }
        if lower.contains("unsupported url") {
            return "Ce site n'est pas pris en charge."
        }
        if lower.contains("not available") || lower.contains("removed") || lower.contains("404") {
            return "Ce contenu n'est plus disponible."
        }
        if lower.contains("timed out") || lower.contains("network") || lower.contains("resolve") {
            return "Connexion impossible. Vérifie Internet puis réessaie."
        }
        if lower.contains("drm") {
            return "Ce contenu est protégé (DRM)."
        }
        let line = raw.split(separator: "\n").last.map(String.init) ?? raw
        return line.replacingOccurrences(of: "ERROR: ", with: "")
    }
}

enum YtdlpUpdateState: Equatable {
    case unknown
    case checking
    case upToDate
    case available(String)
    case installing
    case justUpdated
    case failed(String)
}

/// Petite boîte partagée entre le fil de lecture et la tâche principale.
final class PathBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?
    var value: String? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
