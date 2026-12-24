import XCTest
@testable import Typess

final class TranscriberTidyTests: XCTestCase {
    func testJoinsSegmentLines() {
        XCTAssertEqual(Transcriber.tidy(" Hello there.\n How are you?\n"), "Hello there. How are you?")
    }

    func testDropsNonSpeechTags() {
        XCTAssertEqual(Transcriber.tidy("[BLANK_AUDIO]"), "")
        XCTAssertEqual(Transcriber.tidy("Hello [MUSIC] world (applause)"), "Hello world")
    }

    func testKeepsOrdinaryParentheses() {
        XCTAssertEqual(Transcriber.tidy("Call the function (the new one) twice."), "Call the function (the new one) twice.")
    }
}

final class RecorderWavTests: XCTestCase {
    func testHeaderAndSamples() {
        let wav = Recorder.wav(from: [0, 1, -1, 2])
        XCTAssertEqual(wav.count, 44 + 8)
        XCTAssertEqual(String(data: wav[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav[8..<16], encoding: .ascii), "WAVEfmt ")
        func u32(_ at: Int) -> UInt32 { wav[at..<at + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
        func i16(_ at: Int) -> Int16 { wav[at..<at + 2].withUnsafeBytes { $0.loadUnaligned(as: Int16.self) } }
        XCTAssertEqual(u32(4), 36 + 8)       // RIFF size
        XCTAssertEqual(u32(24), 16000)       // sample rate
        XCTAssertEqual(i16(22), 1)           // mono
        XCTAssertEqual(i16(34), 16)          // bits per sample
        XCTAssertEqual(u32(40), 8)           // data size
        XCTAssertEqual([i16(44), i16(46), i16(48), i16(50)], [0, 32767, -32767, 32767])  // out-of-range input is clipped
    }
}

final class ConfigTests: XCTestCase {
    func testMissingKeysTakeDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"hotkey": "fn", "vocabulary": ["Typess"]}"#.utf8))
        XCTAssertEqual(config.hotkey, "fn")
        XCTAssertEqual(config.vocabulary, ["Typess"])
        XCTAssertEqual(config.language, "auto")
        XCTAssertEqual(config.polishStyle, "proofread")
        XCTAssertTrue(config.cleanupEnabled)
        XCTAssertFalse(config.saveLastRecording)
    }

    func testRoundTrip() throws {
        var config = Config()
        config.polishStyle = "light"
        config.whisperPort = 9000
        let decoded = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(decoded.polishStyle, "light")
        XCTAssertEqual(decoded.whisperPort, 9000)
    }

    func testModelPathExpandsTilde() {
        XCTAssertFalse(Config().expandedModelPath.hasPrefix("~"))
    }
}

final class HotkeyTests: XCTestCase {
    func testNamedKeys() {
        XCTAssertEqual(HotkeyMonitor.Key.named("rightOption").keyCode, 61)
        XCTAssertEqual(HotkeyMonitor.Key.named("rightCommand").keyCode, 54)
        XCTAssertEqual(HotkeyMonitor.Key.named("rightControl").keyCode, 62)
        XCTAssertEqual(HotkeyMonitor.Key.named("fn").keyCode, 63)
        XCTAssertEqual(HotkeyMonitor.Key.named("nonsense").keyCode, 61)
    }
}
