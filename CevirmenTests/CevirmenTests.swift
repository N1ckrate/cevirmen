import XCTest
@testable import Cevirmen

final class CevirmenTests: XCTestCase {
    func testSharedAudioRingBufferWriteAndReadRoundTrip() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cevirmen_ring_test_\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let ring = SharedAudioRingBuffer(fileURL: tempURL, capacity: 1024) else {
            XCTFail("Ring buffer initialization failed")
            return
        }
        ring.reset()

        let sampleData = Data((0..<400).map { UInt8($0 % 251) })
        let written = ring.write(sampleData)
        XCTAssertEqual(written, sampleData.count)
        XCTAssertEqual(ring.availableBytes, sampleData.count)

        let readBack = ring.read(maxBytes: 1024)
        XCTAssertEqual(readBack, sampleData)
        XCTAssertEqual(ring.availableBytes, 0)

        // Wrap-around test beyond 1024 bytes
        let chunkA = Data(repeating: 0x1A, count: 700)
        let chunkB = Data(repeating: 0x2B, count: 600)
        ring.write(chunkA)
        ring.write(chunkB)

        // Capacity is 1024, so unread bytes should clamp to latest 1024 bytes
        XCTAssertEqual(ring.availableBytes, 1024)
        let drained = ring.read(maxBytes: 2048)
        XCTAssertEqual(drained.count, 1024)
        XCTAssertEqual(drained.suffix(600), chunkB)
    }

    func testPCMWavEncoderHeaderAndRMS() {
        let samples: [Int16] = Array(repeating: 16_000, count: 1600)
        let pcmData = samples.withUnsafeBufferPointer { Data(buffer: $0) }

        let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: pcmData)
        XCTAssertGreaterThan(rms, 0.5)
        XCTAssertLessThanOrEqual(rms, 1.0)

        let wav = PCMWavEncoder.wrapPCM16AsWAV(pcmData: pcmData, sampleRate: 16_000, channels: 1)
        XCTAssertEqual(wav.count, 44 + pcmData.count)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")
    }

    func testSRTExportFormatting() {
        let lines: [TranscriptExporter.ExportableLine] = [
            .init(timestampSeconds: 1.25, originalText: "Hello world", translatedText: "Merhaba dünya"),
            .init(timestampSeconds: 5.5, originalText: "Nice play!", translatedText: "Harika hamle!")
        ]

        let srt = TranscriptExporter.generateSRT(from: lines, includeDualSubtitle: true)
        XCTAssertTrue(srt.contains("00:00:01,250 --> 00:00:05,450"))
        XCTAssertTrue(srt.contains("Hello world\nMerhaba dünya"))
        XCTAssertTrue(srt.contains("00:00:05,500 --> 00:00:09,000"))
    }

    func testGeminiPromptJSONParsingWithMarkdownFences() {
        let noisy = """
        ```json
        {"lang":"en","original":"Let's deploy this build","translation":"Bu sürümü yayına alalım"}
        ```
        """
        let parsed = GeminiPromptBuilder.parseSubtitleJSON(noisy, latencyMs: 210)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.detectedLanguageCode, "EN")
        XCTAssertEqual(parsed?.originalText, "Let's deploy this build")
        XCTAssertEqual(parsed?.translatedText, "Bu sürümü yayına alalım")
        XCTAssertEqual(parsed?.latencyMs, 210)
    }

    func testDirectStreamURLDetection() {
        XCTAssertTrue(AppState.isDirectStreamURL("https://cdn.example.com/live/master.m3u8"))
        XCTAssertTrue(AppState.isDirectStreamURL("https://cdn.example.com/clip.mp4?token=abc"))
        XCTAssertFalse(AppState.isDirectStreamURL("https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
    }
}
