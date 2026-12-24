import AVFoundation
import Speech
import SwiftUI
import UIKit

struct DictationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Receives microphone buffers on the audio thread and hands them to whichever
/// dictation is in progress.
final class BufferSink: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<AVAudioPCMBuffer>.Continuation?
    var onLevel: ((Float) -> Void)?

    func set(_ continuation: AsyncStream<AVAudioPCMBuffer>.Continuation?) {
        lock.lock(); self.continuation = continuation; lock.unlock()
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let target = continuation; lock.unlock()
        guard let target, let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength)
        else { return }
        copy.frameLength = buffer.frameLength
        let channels = Int(buffer.format.channelCount)
        if let source = buffer.floatChannelData, let destination = copy.floatChannelData {
            for channel in 0..<channels {
                destination[channel].update(from: source[channel], count: Int(buffer.frameLength))
            }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += source[0][i] * source[0][i] }
            let level = min(1, (sum / Float(max(1, buffer.frameLength))).squareRoot() * 12)
            DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
        }
        target.yield(copy)
    }
}

/// Records, transcribes and proofreads one dictation at a time, either for the
/// app's own screen or on behalf of the keyboard.
@MainActor
final class DictationEngine: ObservableObject {
    enum Phase: String { case idle, listening, transcribing, polishing }

    @Published private(set) var phase: Phase = .idle
    /// A keyboard session is running: the microphone stays ready in the background.
    @Published private(set) var standby = false
    @Published private(set) var level: Float = 0
    @Published private(set) var lastText = ""
    @Published private(set) var notice: String?

    private struct Active {
        let analyzer: SpeechAnalyzer
        let rawInput: AsyncStream<AVAudioPCMBuffer>.Continuation
        let feeder: Task<Void, Never>
        let collector: Task<String, Error>
    }

    private let engine = AVAudioEngine()
    private let sink = BufferSink()
    private var active: Active?
    private var startTask: Task<Void, Never>?
    private var forKeyboard = false
    private var heartbeat: Timer?
    private var lastActivity = Date()
    private var observers: [SignalObserver] = []
    /// A keyboard session ends by itself after this long without a dictation.
    private let standbyTimeout: TimeInterval = 600

    init() {
        sink.onLevel = { [weak self] level in
            guard let self, self.phase == .listening else { return }
            self.level = level
        }
        observers = [
            SignalObserver(.start) { [weak self] in
                guard let self, self.standby else { return }
                self.start(forKeyboard: true)
            },
            SignalObserver(.stop) { [weak self] in self?.stop() },
            SignalObserver(.cancel) { [weak self] in self?.cancel() },
        ]
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                               queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                == AVAudioSession.InterruptionType.began.rawValue
            guard began else { return }
            Task { @MainActor in
                self?.cancel()
                self?.endStandby()
            }
        }
        setPhase(.idle)
    }

    // MARK: Keyboard session

    func beginStandby() {
        Task {
            do {
                guard await AVAudioApplication.requestRecordPermission() else {
                    throw DictationError("Microphone access is off. Turn it on in Settings › Typess.")
                }
                try startEngine()
                standby = true
                lastActivity = Date()
                heartbeat?.invalidate()
                heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.beat() }
                }
                beat()
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    func endStandby() {
        heartbeat?.invalidate()
        heartbeat = nil
        standby = false
        Shared.defaults.set(0, forKey: Shared.Key.aliveAt)
        Shared.post(.changed)
        stopEngineIfUnused()
    }

    private func beat() {
        if phase == .idle, Date().timeIntervalSince(lastActivity) > standbyTimeout {
            endStandby()
            return
        }
        Shared.defaults.set(Date().timeIntervalSince1970, forKey: Shared.Key.aliveAt)
    }

    // MARK: Dictation

    func toggle() {
        if phase == .listening { stop() } else { start(forKeyboard: false) }
    }

    func start(forKeyboard: Bool) {
        guard phase == .idle else { return }
        self.forKeyboard = forKeyboard
        notice = nil
        lastActivity = Date()
        setPhase(.listening)
        startTask = Task { await self.prepare() }
    }

    private func prepare() async {
        do {
            guard await AVAudioApplication.requestRecordPermission() else {
                throw DictationError("Microphone access is off. Turn it on in Settings › Typess.")
            }
            try startEngine()
            // Capture from this moment, so nothing said while the recognizer loads is lost.
            let (raw, rawInput) = AsyncStream<AVAudioPCMBuffer>.makeStream()
            sink.set(rawInput)

            let (module, pieces) = try await Self.makeRecognizer(for: preferredLocale())
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                notice = "Downloading the speech model for this language…"
                try await request.downloadAndInstall()
                notice = nil
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                throw DictationError("Speech recognition is not available on this device.")
            }
            let analyzer = SpeechAnalyzer(modules: [module])
            let (inputs, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
            let feeder = Task.detached {
                var converter: AVAudioConverter?
                for await buffer in raw {
                    if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
                    guard let converter, let converted = Self.convert(buffer, with: converter, to: format) else { continue }
                    inputContinuation.yield(AnalyzerInput(buffer: converted))
                }
                inputContinuation.finish()
            }
            let collector = Task<String, Error> {
                var text = ""
                for try await piece in pieces { text += piece }
                return text
            }
            try await analyzer.start(inputSequence: inputs)
            active = Active(analyzer: analyzer, rawInput: rawInput, feeder: feeder, collector: collector)
        } catch {
            sink.set(nil)
            fail(error.localizedDescription)
        }
    }

    func stop() {
        guard phase == .listening else { return }
        setPhase(.transcribing)
        Task {
            await startTask?.value
            guard let active else { return }
            self.active = nil
            sink.set(nil)
            active.rawInput.finish()
            await active.feeder.value
            do {
                try await active.analyzer.finalizeAndFinishThroughEndOfInput()
                var text = try await active.collector.value
                text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    fail("Didn't catch that")
                    return
                }
                let style = Shared.defaults.string(forKey: Shared.Key.polishStyle) ?? "proofread"
                if style != "off", text.count >= 12 {
                    setPhase(.polishing)
                    text = await Polisher.polish(text, style: style) ?? text
                }
                deliver(text)
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    func cancel() {
        guard phase == .listening else { return }
        Task {
            await startTask?.value
            if let active {
                self.active = nil
                sink.set(nil)
                active.rawInput.finish()
                active.collector.cancel()
                await active.analyzer.cancelAndFinishNow()
            }
            finish()
        }
    }

    private func deliver(_ text: String) {
        lastText = text
        if forKeyboard {
            Shared.defaults.set(text, forKey: Shared.Key.result)
            Shared.defaults.set(Date().timeIntervalSince1970, forKey: Shared.Key.resultAt)
            Shared.defaults.set(UUID().uuidString, forKey: Shared.Key.resultID)
        } else {
            UIPasteboard.general.string = text
        }
        finish()
    }

    private func fail(_ message: String) {
        notice = message
        active = nil
        finish()
    }

    private func finish() {
        level = 0
        lastActivity = Date()
        setPhase(.idle)
        stopEngineIfUnused()
    }

    private func setPhase(_ newPhase: Phase) {
        phase = newPhase
        Shared.defaults.set(newPhase.rawValue, forKey: Shared.Key.state)
        Shared.defaults.set(notice ?? "", forKey: Shared.Key.notice)
        Shared.post(.changed)
    }

    // MARK: Audio

    private func startEngine() throws {
        guard !engine.isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw DictationError("No microphone available.")
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [sink] buffer, _ in
            sink.push(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    private func stopEngineIfUnused() {
        guard !standby, phase == .idle, engine.isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func preferredLocale() -> Locale {
        let choice = Shared.defaults.string(forKey: Shared.Key.language) ?? "system"
        return choice == "system" ? Locale.current : Locale(identifier: choice)
    }

    /// Picks the best on-device recognizer for the locale and returns it with
    /// the stream of finished text pieces it produces.
    static func makeRecognizer(for locale: Locale) async throws
        -> (any SpeechModule, AsyncThrowingStream<String, Error>)
    {
        if SpeechTranscriber.isAvailable, let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            let transcriber = SpeechTranscriber(locale: supported, preset: .transcription)
            let pieces = AsyncThrowingStream<String, Error> { continuation in
                Task {
                    do {
                        for try await result in transcriber.results {
                            continuation.yield(String(result.text.characters))
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
            return (transcriber, pieces)
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            let transcriber = DictationTranscriber(locale: supported, preset: .longDictation)
            let pieces = AsyncThrowingStream<String, Error> { continuation in
                Task {
                    do {
                        for try await result in transcriber.results {
                            continuation.yield(String(result.text.characters) + " ")
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
            return (transcriber, pieces)
        }
        throw DictationError("Speech recognition does not support this language on this device.")
    }

    private nonisolated static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter,
                                            to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}

#if DEBUG
extension DictationEngine {
    /// Development check: runs a recording through the recognizer (or takes
    /// `text` as if it had been heard) and then the proofreader, and prints
    /// both results. Launch with `-selftest <audio file>` or `-polishtest <text>`.
    static func selfTest(file: String?, text given: String?) async {
        var text = given ?? ""
        if let file {
            do {
                let (module, pieces) = try await makeRecognizer(for: Locale(identifier: "en-US"))
                print("SELFTEST recognizer: \(type(of: module))")
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try await request.downloadAndInstall()
                }
                let analyzer = SpeechAnalyzer(modules: [module])
                let started = Date()
                try await analyzer.start(inputAudioFile: AVAudioFile(forReading: URL(fileURLWithPath: file)), finishAfterFile: true)
                for try await piece in pieces { text += piece }
                print("SELFTEST raw (\(String(format: "%.1f", Date().timeIntervalSince(started)))s): \(text)")
            } catch {
                print("SELFTEST recognition error: \(error)")
            }
        }
        if !text.isEmpty {
            print("SELFTEST model available: \(Polisher.isAvailable)")
            let started = Date()
            let polished = await Polisher.polish(text, style: "proofread")
            print("SELFTEST polished (\(String(format: "%.1f", Date().timeIntervalSince(started)))s): \(polished ?? "<nil>")")
        }
        exit(0)
    }
}
#endif
