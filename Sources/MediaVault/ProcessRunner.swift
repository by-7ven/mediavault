import Foundation
import MediaVaultCore

/// Lance un outil en ligne de commande et transmet sa sortie ligne par ligne.
final class ProcessRunner: @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false

    struct Result {
        var status: Int32
        var errorTail: String
        var output: Data
    }

    /// `onLine` est appelé sur un fil d'arrière-plan.
    func run(
        _ executable: URL,
        arguments: [String],
        collectOutput: Bool = false,
        onLine: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> Result {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Result, Error>) in
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.executableURL = executable
                process.arguments = arguments
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice
                var environment = ProcessInfo.processInfo.environment
                // Ouverte depuis le Finder, l'app a un PATH minimal.
                environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                environment["PYTHONUNBUFFERED"] = "1"
                process.environment = environment

                let buffers = LineBuffers(collect: collectOutput, onLine: onLine)
                outPipe.fileHandleForReading.readabilityHandler = { handle in
                    buffers.appendOut(handle.availableData)
                }
                errPipe.fileHandleForReading.readabilityHandler = { handle in
                    buffers.appendErr(handle.availableData)
                }
                process.terminationHandler = { [weak self] process in
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    buffers.appendOut(outPipe.fileHandleForReading.readDataToEndOfFile())
                    buffers.appendErr(errPipe.fileHandleForReading.readDataToEndOfFile())
                    buffers.flush()
                    if self?.isCancelled == true {
                        continuation.resume(throwing: MediaVaultError.cancelled)
                    } else {
                        continuation.resume(returning: Result(
                            status: process.terminationStatus,
                            errorTail: buffers.errorTail,
                            output: buffers.collected
                        ))
                    }
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: MediaVaultError.toolMissing(executable.lastPathComponent))
                }
            }
        } onCancel: {
            cancel()
        }
    }

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        if process.isRunning { process.terminate() }
    }
}

/// Découpe les flux en lignes (yt-dlp utilise aussi des retours chariot).
private final class LineBuffers: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()
    private var errLines: [String] = []
    private(set) var collected = Data()
    private let collect: Bool
    private let onLine: @Sendable (String) -> Void

    init(collect: Bool, onLine: @escaping @Sendable (String) -> Void) {
        self.collect = collect
        self.onLine = onLine
    }

    var errorTail: String {
        lock.lock(); defer { lock.unlock() }
        return errLines.suffix(6).joined(separator: "\n")
    }

    func appendOut(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        if collect { collected.append(data) }
        out.append(data)
        let lines = drain(&out)
        lock.unlock()
        lines.forEach(onLine)
    }

    func appendErr(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        err.append(data)
        let lines = drain(&err)
        errLines.append(contentsOf: lines)
        if errLines.count > 50 { errLines.removeFirst(errLines.count - 50) }
        lock.unlock()
        lines.forEach(onLine)
    }

    func flush() {
        lock.lock()
        let rest = [out, err].compactMap { String(data: $0, encoding: .utf8) }.filter { !$0.isEmpty }
        if let last = String(data: err, encoding: .utf8), !last.isEmpty { errLines.append(last) }
        out.removeAll()
        err.removeAll()
        lock.unlock()
        rest.forEach(onLine)
    }

    private func drain(_ buffer: inout Data) -> [String] {
        var lines: [String] = []
        while let index = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let line = buffer[buffer.startIndex..<index]
            buffer.removeSubrange(buffer.startIndex...index)
            if let text = String(data: line, encoding: .utf8), !text.isEmpty { lines.append(text) }
        }
        return lines
    }
}
