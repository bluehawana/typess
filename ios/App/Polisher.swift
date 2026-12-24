import Foundation
import FoundationModels
import TypessCore

/// Proofreads a transcript with the language model built into the device.
/// Returns nil when the model is unavailable or its reply is unusable, and the
/// caller keeps the raw transcript.
enum Polisher {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    static func polish(_ raw: String, style: String) async -> String? {
        guard isAvailable else { return nil }
        do {
            let instructions: String = Polish.instructions(style: style)
            let session = LanguageModelSession(instructions: instructions)
            let prompt: String = Polish.wrap(raw)
            let response = try await session.respond(to: prompt, options: GenerationOptions(samplingMode: .greedy))
            return Polish.accept(output: response.content, raw: raw)
        } catch {
            NSLog("Typess polish failed: \(error)")
            return nil
        }
    }
}
