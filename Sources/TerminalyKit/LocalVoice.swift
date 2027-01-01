import CryptoKit
import Darwin
import Foundation

/// Speech to text on this Mac with TinyASR: free, without a key, and the audio does not leave the machine.
/// The engine is the `tly-asr` helper (`asr/`), one process per recording; its model is downloaded once,
/// when it is first chosen. Owned by `tly web`.
public final class LocalVoice: @unchecked Sendable {
    public struct Failure: LocalizedError {
        public var message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    public enum State: Equatable, Sendable {
        case missing
        /// Percentage done.
        case downloading(Int)
        case ready
        case failed(String)
    }

    struct Part {
        var name: String
        /// Of the compressed file, as published.
        var sha256: String
        var bytes: Int
    }

    public static let engineName = "TinyASR"
    /// What the model knows; it has to be told which one.
    public static let languages = ["es", "en", "it", "pt"]
    /// The model files must match the engine's version: same commit as `asr/vendor/tinyasr`.
    static let commit = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
    static let model = Part(name: "en-es-it-pt.tzf", sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20", bytes: 32_201_841)
    static let vad = Part(name: "silero_vad.onnx", sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13", bytes: 1_936_861)

    private let helper: String?
    private let lock = NSLock()
    private var current: State
    private var download: Task<Void, Error>?
    /// One recording at a time: each run takes several cores for a moment.
    private let work = DispatchQueue(label: "tly.asr")
    /// Called on any thread whenever `state` changes. Set before anything else is called.
    public var onChange: (@Sendable () -> Void)?

    /// `executable` is the running `tly`: the helper sits next to it in the app, or in `.build/asr` in the repo.
    public init(executable: String) {
        var dir = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent()
        var places = [ProcessInfo.processInfo.environment["TERMINALY_ASR"] ?? "", dir.appendingPathComponent("tly-asr").path]
        while dir.lastPathComponent != ".build", dir.path != "/" { dir.deleteLastPathComponent() }
        if dir.path != "/" { places.append(dir.appendingPathComponent("asr/release/tly-asr").path) }
        helper = places.first { FileManager.default.isExecutableFile(atPath: $0) }
        current = Self.installed ? .ready : .missing
    }

    public var available: Bool { helper != nil }
    public var state: State { lock.withLock { current } }

    static var folder: URL { TerminalyPaths.stateDir.appendingPathComponent("models/tinyasr-\(commit.prefix(8))") }
    static var installed: Bool {
        [model, vad].allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.name).path) }
    }

    private func set(_ state: State) {
        let changed = lock.withLock { () -> Bool in
            defer { current = state }
            return current != state
        }
        if changed { onChange?() }
    }

    // MARK: Model

    /// Starts the download, unless it is under way or already done.
    public func startDownload() {
        guard available else { return }
        let started = lock.withLock { () -> Bool in
            guard download == nil, current != .ready else { return false }
            current = .downloading(0)
            download = Task { [weak self] in
                do {
                    try await self?.fetchModel()
                    self?.finished(.ready)
                } catch {
                    self?.finished(.failed(error.localizedDescription))
                    throw error
                }
            }
            return true
        }
        if started { onChange?() }
    }

    private func finished(_ state: State) {
        lock.withLock { download = nil }
        set(state)
    }

    private func fetchModel() async throws {
        // The tests serve their own files.
        let env = ProcessInfo.processInfo.environment
        let base = env["TERMINALY_TINYASR_URL"] ?? "https://raw.githubusercontent.com/dkaraush/tinyasr/\(Self.commit)/models"
        let sums = env["TERMINALY_TINYASR_SHA256"]?.components(separatedBy: ",")
        let total = Self.model.bytes + Self.vad.bytes
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var before = 0
        for (i, part) in [Self.model, Self.vad].enumerated() {
            guard let url = URL(string: "\(base)/\(part.name).gz") else { throw Failure("bad model address") }
            let target = Self.folder.appendingPathComponent(part.name)
            let packed = target.appendingPathExtension("gz.part"), unpacked = target.appendingPathExtension("part")
            defer { unlink(packed.path); unlink(unpacked.path) }
            let done = before
            try await ModelDownload.fetch(url, to: packed) { [weak self] bytes in
                self?.set(.downloading(min(99, (done + Int(bytes)) * 100 / total)))
            }
            let digest = SHA256.hash(data: try Data(contentsOf: packed, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard digest == (sums.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? part.sha256) else {
                throw Failure("the downloaded model is damaged")
            }
            try Self.gunzip(packed, to: unpacked)
            guard rename(unpacked.path, target.path) == 0 else { throw Failure("could not save the model") }
            before += part.bytes
        }
    }

    private static func gunzip(_ source: URL, to target: URL) throws {
        FileManager.default.createFile(atPath: target.path, contents: nil)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        process.arguments = ["-c", source.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: target)
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("could not unpack the model") }
    }

    // MARK: Transcription

    /// `wav` is what the page sends: 16-bit mono PCM at 16 kHz. Waits for a download under way.
    public func transcribe(wav: Data, language: String) async throws -> OpenRouter.Transcript {
        guard let helper else { throw Failure("\(Self.engineName) is not in this build") }
        if let download = lock.withLock({ download }) { try await download.value }
        guard Self.installed else {
            set(.missing)
            throw Failure("the \(Self.engineName) model is not downloaded")
        }
        return try await withCheckedThrowingContinuation { done in
            work.async { done.resume(with: Result { try Self.run(helper, wav: wav, language: language) }) }
        }
    }

    private static func run(_ helper: String, wav: Data, language: String) throws -> OpenRouter.Transcript {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: helper)
        process.arguments = ["--model", folder.appendingPathComponent(model.name).path,
                             "--vad", folder.appendingPathComponent(vad.name).path, "--lang", language]
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // A helper that ends without reading everything must be an error here, not a signal.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let limit = ProcessInfo.processInfo.environment["TERMINALY_ASR_TIMEOUT"].flatMap(Double.init) ?? 60
        let late = Flag()
        let timer = DispatchWorkItem {
            guard process.isRunning else { return }
            late.raise()
            kill(process.processIdentifier, SIGKILL)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: timer)
        // Apart: more audio than a pipe holds would wait here for a helper that waits to be read.
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf: wav)
            try? input.fileHandleForWriting.close()
        }
        let text = output.fileHandleForReading.readDataToEndOfFile()
        let complaint = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timer.cancel()
        if late.isUp { throw Failure("\(engineName) took too long") }
        guard process.terminationStatus == 0, let transcript = parse(text) else {
            let why = OpenRouter.oneLine(String(decoding: complaint.prefix(300), as: UTF8.self))
            throw Failure(why.isEmpty ? "\(engineName) stopped unexpectedly" : why)
        }
        return transcript
    }

    /// The helper's answer (pure, covered by the self-test).
    public static func parse(_ data: Data) -> OpenRouter.Transcript? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = obj["text"] as? String else { return nil }
        return OpenRouter.Transcript(text: OpenRouter.oneLine(text), seconds: obj["seconds"] as? Double, cost: nil)
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var up = false
        func raise() { lock.withLock { up = true } }
        var isUp: Bool { lock.withLock { up } }
    }
}

/// One file to disk, telling how much has arrived (URLSession's async download does not).
private final class ModelDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL
    private let progress: @Sendable (Int64) -> Void
    private var done: CheckedContinuation<Void, Error>?
    private var problem: Error?

    private init(target: URL, progress: @escaping @Sendable (Int64) -> Void) {
        self.target = target
        self.progress = progress
    }

    static func fetch(_ url: URL, to target: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let delegate = ModelDownload(target: target, progress: progress)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 30 * 60
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            delegate.done = c
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { problem = LocalVoice.Failure("the model server answered \(status)"); return }
        do {
            unlink(target.path)
            try FileManager.default.moveItem(at: location, to: target)
        } catch { problem = error }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let failure = error ?? problem { done?.resume(throwing: failure) } else { done?.resume() }
        done = nil
    }
}
