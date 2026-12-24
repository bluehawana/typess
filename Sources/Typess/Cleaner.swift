import Foundation
import TypessCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a raw transcript into the text the speaker meant to type, using a
/// local model served by Ollama. Any failure returns nil and the caller keeps
/// the raw transcript.
struct Cleaner {
    let config: Config

    func clean(_ raw: String) async -> String? {
        guard let url = URL(string: config.ollamaURL)?.appendingPathComponent("api/chat") else { return nil }
        var system = Polish.instructions(style: config.polishStyle)
        if !config.vocabulary.isEmpty {
            system += "\n\nSpell these names and terms exactly as written when the speaker says them: "
                + config.vocabulary.joined(separator: ", ")
        }
        let payload: [String: Any] = [
            "model": config.cleanupModel,
            "stream": false,
            "think": false,
            "keep_alive": -1,  // stay loaded so no dictation waits on a model reload
            "options": ["temperature": 0],
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": Polish.wrap(raw)],
            ],
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = config.cleanupTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  var text = message["content"] as? String
            else {
                log("cleanup: unexpected response \(String(data: data.prefix(200), encoding: .utf8) ?? "")")
                return nil
            }
            guard let accepted = Polish.accept(output: text, raw: raw) else {
                log("cleanup: result rejected, keeping raw transcript")
                return nil
            }
            text = accepted
            return text
        } catch {
            log("Ollama unavailable (\(error.localizedDescription)), trying the built-in model")
            return await cleanWithSystemModel(raw, instructions: system)
        }
    }

    /// Fallback for Macs without Ollama: the language model that ships with
    /// macOS 26 and later on Apple Intelligence Macs.
    private func cleanWithSystemModel(_ raw: String, instructions: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            do {
                let session = LanguageModelSession(instructions: instructions)
                let prompt: String = Polish.wrap(raw)
                let response = try await session.respond(to: prompt, options: GenerationOptions(samplingMode: .greedy))
                return Polish.accept(output: response.content, raw: raw)
            } catch {
                log("built-in model failed: \(error)")
            }
        }
        #endif
        return nil
    }

    /// Loads the model into memory so the first dictation is not slow.
    func warmUp() async {
        _ = await clean("hello")
    }
}
