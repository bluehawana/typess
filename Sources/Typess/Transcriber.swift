import Foundation

struct PipelineError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Speech to text through a local whisper.cpp server that this app starts and
/// keeps running, so the model stays loaded between dictations.
final class Transcriber {
    private var process: Process?
    private var config: Config

    init(config: Config) { self.config = config }

    private var baseURL: URL { URL(string: "http://127.0.0.1:\(config.whisperPort)")! }

    func update(config newConfig: Config) {
        let restart = newConfig.modelPath != config.modelPath || newConfig.whisperPort != config.whisperPort
            || newConfig.whisperServerPath != config.whisperServerPath
        config = newConfig
        if restart {
            stop()
            startServer()
        }
    }

    func startServer() {
        guard process == nil else { return }
        guard FileManager.default.isExecutableFile(atPath: config.whisperServerPath) else {
            log("whisper-server not found at \(config.whisperServerPath)")
            return
        }
        guard FileManager.default.fileExists(atPath: config.expandedModelPath) else {
            log("model not found at \(config.expandedModelPath)")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: config.whisperServerPath)
        p.arguments = ["-m", config.expandedModelPath, "--host", "127.0.0.1",
                       "--port", String(config.whisperPort), "-l", "auto", "-sns"]
        let serverLog = logURL.deletingLastPathComponent().appendingPathComponent("whisper-server.log")
        FileManager.default.createFile(atPath: serverLog.path, contents: nil)
        if let handle = try? FileHandle(forWritingTo: serverLog) {
            p.standardOutput = handle
            p.standardError = handle
        }
        do {
            try p.run()
            process = p
            log("whisper-server started, pid \(p.processIdentifier)")
        } catch {
            log("whisper-server failed to start: \(error)")
        }
    }

    func stop() {
        process?.terminate()
        process = nil
    }

    /// Waits until the server answers, which takes a few seconds while the model loads.
    func waitUntilReady(timeout: TimeInterval = 40) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var request = URLRequest(url: baseURL)
        request.timeoutInterval = 2
        while Date() < deadline {
            if let (_, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse) != nil {
                return true
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return false
    }

    func transcribe(wav: Data) async throws -> String {
        guard FileManager.default.fileExists(atPath: config.expandedModelPath) else {
            throw PipelineError("Speech model missing")
        }
        if process?.isRunning != true {
            process = nil
            startServer()
        }
        guard await waitUntilReady() else { throw PipelineError("Speech engine not responding") }

        let boundary = "typess-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("response_format", "json")
        field("temperature", "0.0")
        field("language", config.language)
        if !config.vocabulary.isEmpty {
            field("prompt", config.vocabulary.joined(separator: ", "))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: baseURL.appendingPathComponent("inference"))
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["text"] as? String
        else {
            log("whisper-server bad response: \(String(data: data.prefix(300), encoding: .utf8) ?? "")")
            throw PipelineError("Transcription failed")
        }
        return Transcriber.tidy(text)
    }

    /// Joins Whisper's segment lines and drops non-speech tags such as [BLANK_AUDIO].
    static func tidy(_ text: String) -> String {
        var t = text.replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*(music|applause|silence|laughs?)[^)]*\)"#,
                                          with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
