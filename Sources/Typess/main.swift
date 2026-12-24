import AppKit

// `Typess --transcribe file.wav` runs one 16 kHz mono WAV through the same
// pipeline as a dictation and prints both stages, without the menu bar app.
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--transcribe"), index + 1 < arguments.count {
    let path = arguments[index + 1]
    Task {
        let config = Config.load()
        let transcriber = Transcriber(config: config)
        do {
            let wav = try Data(contentsOf: URL(fileURLWithPath: path))
            let started = Date()
            let raw = try await transcriber.transcribe(wav: wav)
            print("raw      (\(String(format: "%.1f", Date().timeIntervalSince(started)))s): \(raw)")
            let polishStart = Date()
            let cleaned = await Cleaner(config: config).clean(raw)
            print("polished (\(String(format: "%.1f", Date().timeIntervalSince(polishStart)))s): \(cleaned ?? "<cleanup unavailable>")")
            transcriber.stop()
            exit(0)
        } catch {
            print("error: \(error.localizedDescription)")
            transcriber.stop()
            exit(1)
        }
    }
    dispatchMain()
}

// `Typess --polish "some text"` runs only the polish step on the given text.
if let index = arguments.firstIndex(of: "--polish"), index + 1 < arguments.count {
    let text = arguments[index + 1]
    Task {
        print(await Cleaner(config: Config.load()).clean(text) ?? "<polish unavailable>")
        exit(0)
    }
    dispatchMain()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
