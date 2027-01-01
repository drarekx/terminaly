import Darwin
import Foundation

/// Dictation settings for the web page. Owned by `tly web`, in `voice.json` in the state dir with 0600
/// permissions because it holds the OpenRouter key. The page can replace the key but never reads it back.
public struct VoiceConfig: Codable, Equatable, Sendable {
    public var key: String
    public var model: String
    /// ISO 639-1 code; empty lets the model detect it.
    public var language: String
    /// Who turns the audio into text: `openrouter` or `local`. Optional, like every later field: a file that
    /// does not decode would lose the saved key.
    public var engine: String?
    /// The local engine cannot detect the language and knows fewer, so it has its own.
    public var localLanguage: String?

    /// The one to use. Until one is chosen it is the local one (free, private, no key), except where a key
    /// was saved before there was a choice: those dictations keep working as they did.
    public var currentEngine: String { engine ?? (key.isEmpty ? "local" : "openrouter") }

    /// Multilingual, quick and among the cheapest.
    public static let defaultModel = "openai/whisper-large-v3-turbo"

    public init(key: String = "", model: String = VoiceConfig.defaultModel, language: String = "") {
        self.key = key
        self.model = model
        self.language = language
    }

    public static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("voice.json") }

    public static func load() -> VoiceConfig {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(VoiceConfig.self, from: data) else { return VoiceConfig() }
        return config
    }

    /// Private from its first byte: written aside with its permissions and then moved into place.
    public func save() throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(self)
        let temp = Self.url.path + ".\(getpid()).tmp"
        unlink(temp)
        guard FileManager.default.createFile(atPath: temp, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temp, Self.url.path) == 0 else {
            unlink(temp)
            throw OpenRouter.Failure(message: "could not write \(Self.url.lastPathComponent)")
        }
    }
}

/// The two OpenRouter requests dictation needs: which speech-to-text models there are, and a transcription.
public enum OpenRouter {
    public struct Failure: LocalizedError {
        public var message: String
        /// HTTP status, 0 if there was no answer.
        public var status: Int
        public init(message: String, status: Int = 0) { self.message = message; self.status = status }
        public var errorDescription: String? { message }
    }

    public struct Model: Equatable, Sendable {
        public var id: String
        public var name: String
    }

    public struct Transcript: Equatable, Sendable {
        public var text: String
        /// Seconds of audio and price in dollars, when the provider tells.
        public var seconds: Double?
        public var cost: Double?
    }

    /// `TERMINALY_OPENROUTER_URL` points the tests at a stand-in.
    static var base: String {
        ProcessInfo.processInfo.environment["TERMINALY_OPENROUTER_URL"] ?? "https://openrouter.ai/api/v1"
    }

    /// The public catalogue; needs no key.
    public static func models() async throws -> [Model] {
        guard let url = URL(string: base + "/audio/transcriptions/models") else { throw Failure(message: "bad OpenRouter address") }
        return parseModels(try await fetch(URLRequest(url: url, timeoutInterval: 15)))
    }

    /// `wav` is a whole WAV file in base64.
    public static func transcribe(wav: String, config: VoiceConfig) async throws -> Transcript {
        guard let url = URL(string: base + "/audio/transcriptions") else { throw Failure(message: "bad OpenRouter address") }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Bearer " + config.key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": config.model, "input_audio": ["data": wav, "format": "wav"]]
        if !config.language.isEmpty { body["language"] = config.language }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await fetch(request)
        guard let transcript = parseTranscript(data) else { throw Failure(message: "OpenRouter sent no text") }
        return transcript
    }

    private static func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Failure(message: parseError(data) ?? "OpenRouter answered \(status)", status: status)
        }
        return data
    }

    // MARK: Answers (pure, covered by the self-test)

    public static func parseModels(_ data: Data) -> [Model] {
        let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            // Batch models answer hours later.
            guard let id = item["id"] as? String, !id.hasSuffix(":batch") else { return nil }
            return Model(id: id, name: item["name"] as? String ?? id)
        }
        .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    public static func parseTranscript(_ data: Data) -> Transcript? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = obj["text"] as? String else { return nil }
        let usage = obj["usage"] as? [String: Any]
        return Transcript(text: oneLine(text), seconds: usage?["seconds"] as? Double, cost: usage?["cost"] as? Double)
    }

    static func parseError(_ data: Data) -> String? {
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (obj?["error"] as? [String: Any])?["message"] as? String
    }

    /// What was said goes into a terminal: a line break would run it in a shell, and a control character
    /// could do anything. Every run of either becomes one space.
    public static func oneLine(_ text: String) -> String {
        let unwanted = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        return text.components(separatedBy: unwanted).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
