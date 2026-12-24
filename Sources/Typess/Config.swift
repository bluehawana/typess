import Foundation

/// User settings, stored as JSON in ~/Library/Application Support/Typess/config.json.
/// Every key is optional in the file; missing keys take the defaults below.
struct Config: Codable {
    /// Key to hold while speaking: rightOption, rightCommand, rightControl or fn.
    var hotkey = "rightOption"
    /// Whisper language code ("en", "zh", "sv", …) or "auto".
    var language = "auto"
    var modelPath = "~/Library/Application Support/Typess/models/ggml-large-v3-turbo-q5_0.bin"
    var whisperServerPath = "/opt/homebrew/bin/whisper-server"
    var whisperPort = 8178
    /// Rewrite the raw transcript with a local LLM (fillers, punctuation, self-corrections).
    var cleanupEnabled = true
    /// "proofread" also repairs grammar and sentence structure; "light" only
    /// removes fillers and fixes punctuation.
    var polishStyle = "proofread"
    var ollamaURL = "http://127.0.0.1:11434"
    var cleanupModel = "qwen3.5-4b:q4"
    /// Seconds to wait for the cleanup model before falling back to the raw transcript.
    var cleanupTimeout = 10.0
    /// Names and jargon the recognizer should spell correctly.
    var vocabulary: [String] = []
    var appendSpace = true
    var restoreClipboard = true
    /// Troubleshooting: keep the most recent recording as ~/Library/Logs/Typess/last.wav.
    var saveLastRecording = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        modelPath = try c.decodeIfPresent(String.self, forKey: .modelPath) ?? d.modelPath
        whisperServerPath = try c.decodeIfPresent(String.self, forKey: .whisperServerPath) ?? d.whisperServerPath
        whisperPort = try c.decodeIfPresent(Int.self, forKey: .whisperPort) ?? d.whisperPort
        cleanupEnabled = try c.decodeIfPresent(Bool.self, forKey: .cleanupEnabled) ?? d.cleanupEnabled
        polishStyle = try c.decodeIfPresent(String.self, forKey: .polishStyle) ?? d.polishStyle
        ollamaURL = try c.decodeIfPresent(String.self, forKey: .ollamaURL) ?? d.ollamaURL
        cleanupModel = try c.decodeIfPresent(String.self, forKey: .cleanupModel) ?? d.cleanupModel
        cleanupTimeout = try c.decodeIfPresent(Double.self, forKey: .cleanupTimeout) ?? d.cleanupTimeout
        vocabulary = try c.decodeIfPresent([String].self, forKey: .vocabulary) ?? d.vocabulary
        appendSpace = try c.decodeIfPresent(Bool.self, forKey: .appendSpace) ?? d.appendSpace
        restoreClipboard = try c.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? d.restoreClipboard
        saveLastRecording = try c.decodeIfPresent(Bool.self, forKey: .saveLastRecording) ?? d.saveLastRecording
    }

    static let supportDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Typess", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let fileURL = supportDir.appendingPathComponent("config.json")

    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL) else {
            let fresh = Config()
            fresh.save()
            return fresh
        }
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            log("config.json is invalid, using defaults: \(error)")
            return Config()
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(self) {
            try? data.write(to: Config.fileURL, options: .atomic)
        }
    }

    var expandedModelPath: String { (modelPath as NSString).expandingTildeInPath }
}

let logURL: URL = {
    let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/Typess", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("typess.log")
}()

func log(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: logURL)
    }
}
