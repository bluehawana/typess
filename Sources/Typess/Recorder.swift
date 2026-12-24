import AVFoundation

/// Captures the microphone as 16 kHz mono samples, the format Whisper expects.
final class Recorder {
    static let sampleRate = 16000.0

    /// Called on the main thread with the loudness (0…1) of each captured chunk.
    var onLevel: ((Float) -> Void)?

    private var engine: AVAudioEngine?
    private var samples: [Float] = []
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "typess.recorder")

    func start(onError: @escaping (String) -> Void) {
        queue.async { [self] in
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.sampleRate > 0, inFormat.channelCount > 0,
                  let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Recorder.sampleRate,
                                                channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: inFormat, to: outFormat)
            else {
                DispatchQueue.main.async { onError("No microphone available") }
                return
            }
            lock.lock(); samples.removeAll(keepingCapacity: true); lock.unlock()
            input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
                self?.append(buffer, converter: converter, outFormat: outFormat)
            }
            do {
                engine.prepare()
                try engine.start()
                self.engine = engine
            } catch {
                input.removeTap(onBus: 0)
                log("audio engine failed: \(error)")
                DispatchQueue.main.async { onError("Microphone failed to start") }
            }
        }
    }

    /// Stops capturing and returns everything recorded since `start`.
    func stop() -> [Float] {
        queue.sync {
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            engine = nil
        }
        lock.lock(); defer { lock.unlock() }
        return samples
    }

    private func append(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, outFormat: AVAudioFormat) {
        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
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
        guard error == nil, let channel = out.floatChannelData?[0], out.frameLength > 0 else { return }
        let chunk = UnsafeBufferPointer(start: channel, count: Int(out.frameLength))
        var sum: Float = 0
        for s in chunk { sum += s * s }
        let rms = (sum / Float(chunk.count)).squareRoot()
        lock.lock(); samples.append(contentsOf: chunk); lock.unlock()
        let level = min(1, rms * 12)
        DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
    }

    /// 16-bit PCM WAV file contents for the given samples.
    static func wav(from samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put32(36 + byteCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(sampleRate)); put32(UInt32(sampleRate) * 2); put16(2); put16(16)
        data.append(contentsOf: Array("data".utf8)); put32(byteCount)
        for s in samples {
            let v = Int16(max(-1, min(1, s)) * 32767)
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}
