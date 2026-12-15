import AVFoundation
import Foundation

/// High-speed audio resampling, PCM16 conversion, RMS metering, and RIFF/WAV encoding utilities.
enum PCMWavEncoder {
    /// Converts Float32 mono samples at `sourceSampleRate` to 16 kHz mono Int16 PCM `Data`.
    static func resampleFloat32ToPCM16(
        samples: UnsafePointer<Float>,
        frameCount: Int,
        sourceSampleRate: Double,
        targetSampleRate: Double = AppGroupConfig.targetSampleRate
    ) -> Data {
        guard frameCount > 0, sourceSampleRate > 0 else { return Data() }
        let ratio = sourceSampleRate / targetSampleRate
        let outputCount = max(1, Int(Double(frameCount) / ratio))
        var outSamples = [Int16](repeating: 0, count: outputCount)

        for i in 0..<outputCount {
            let srcPos = Double(i) * ratio
            let idx0 = min(Int(srcPos), frameCount - 1)
            let idx1 = min(idx0 + 1, frameCount - 1)
            let frac = Float(srcPos - Double(idx0))
            let interpolated = samples[idx0] * (1.0 - frac) + samples[idx1] * frac
            let clamped = max(-1.0, min(1.0, interpolated))
            outSamples[i] = Int16(clamped * Float(Int16.max))
        }

        return outSamples.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Converts an `AVAudioPCMBuffer` (Float32 or Int16, mono or stereo) into 16 kHz mono Int16 PCM `Data`.
    static func convertBufferToPCM16(_ buffer: AVAudioPCMBuffer) -> Data {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return Data() }
        let sourceRate = buffer.format.sampleRate
        let channels = Int(buffer.format.channelCount)
        guard channels > 0 else { return Data() }

        var mono = [Float](repeating: 0, count: frameCount)

        if let floatChannels = buffer.floatChannelData {
            if buffer.format.isInterleaved {
                let interleaved = floatChannels[0]
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += interleaved[i * channels + c]
                    }
                    mono[i] = sum / Float(channels)
                }
            } else {
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += floatChannels[c][i]
                    }
                    mono[i] = sum / Float(channels)
                }
            }
        } else if let int16Channels = buffer.int16ChannelData {
            let scale = 1.0 / Float(Int16.max)
            if buffer.format.isInterleaved {
                let interleaved = int16Channels[0]
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += Float(interleaved[i * channels + c]) * scale
                    }
                    mono[i] = sum / Float(channels)
                }
            } else {
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += Float(int16Channels[c][i]) * scale
                    }
                    mono[i] = sum / Float(channels)
                }
            }
        } else {
            return Data()
        }

        return mono.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return Data() }
            return resampleFloat32ToPCM16(samples: base, frameCount: frameCount, sourceSampleRate: sourceRate)
        }
    }

    /// Computes normalized RMS energy in `[0.0, 1.0]` from 16-bit little-endian mono PCM data.
    static func computeNormalizedRMS(pcm16Data: Data) -> Float {
        let sampleCount = pcm16Data.count / MemoryLayout<Int16>.size
        guard sampleCount > 0 else { return 0 }

        var sumSquares: Double = 0
        pcm16Data.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                let normalized = Double(samples[i]) / Double(Int16.max)
                sumSquares += normalized * normalized
            }
        }

        let rms = sqrt(sumSquares / Double(sampleCount))
        // Map typical speech RMS (0.008 - 0.25) smoothly to visual [0, 1]
        let boosted = min(1.0, max(0.0, rms * 4.5))
        return Float(boosted)
    }

    /// Wraps raw 16 kHz mono Int16 PCM bytes inside a standard 44-byte RIFF/WAVE header.
    static func wrapPCM16AsWAV(
        pcmData: Data,
        sampleRate: UInt32 = UInt32(AppGroupConfig.targetSampleRate),
        channels: UInt16 = UInt16(AppGroupConfig.targetChannels)
    ) -> Data {
        let bitsPerSample: UInt16 = 16
        let byteRate: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)
        let dataSize: UInt32 = UInt32(pcmData.count)
        let chunkSize: UInt32 = 36 + dataSize

        var header = Data(capacity: 44 + pcmData.count)
        header.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        header.appendLittleEndian(chunkSize)
        header.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        header.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        header.appendLittleEndian(UInt32(16))               // Subchunk1Size (PCM)
        header.appendLittleEndian(UInt16(1))                // AudioFormat = 1 (PCM)
        header.appendLittleEndian(channels)
        header.appendLittleEndian(sampleRate)
        header.appendLittleEndian(byteRate)
        header.appendLittleEndian(blockAlign)
        header.appendLittleEndian(bitsPerSample)
        header.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        header.appendLittleEndian(dataSize)
        header.append(pcmData)
        return header
    }

    /// Creates an `AVAudioPCMBuffer` from 16 kHz mono Int16 PCM data for `SFSpeechAudioBufferRecognitionRequest`.
    static func makeSpeechBuffer(from pcm16Data: Data) -> AVAudioPCMBuffer? {
        let sampleCount = pcm16Data.count / MemoryLayout<Int16>.size
        guard sampleCount > 0,
              let format = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: AppGroupConfig.targetSampleRate,
                channels: 1,
                interleaved: true
              ),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)) else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(sampleCount)
        if let dst = buffer.int16ChannelData?[0] {
            pcm16Data.withUnsafeBytes { raw in
                if let src = raw.baseAddress {
                    memcpy(dst, src, sampleCount * MemoryLayout<Int16>.size)
                }
            }
        }
        return buffer
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}

/// Accumulates 16 kHz Int16 mono PCM into overlapping speech chunks with basic energy VAD
/// so Gemini Flash receives crisp phrases with zero clipped words and skips pure silence.
final class OverlappingAudioChunker {
    private let bytesPerSecond = Int(AppGroupConfig.targetSampleRate) * MemoryLayout<Int16>.size // 32,000 B/s
    private let targetChunkBytes: Int
    private let overlapBytes: Int
    private let minPauseFlushBytes: Int
    private let silenceRMSThreshold: Float = 0.035

    private var buffer = Data()
    private var trailingSilentChunks = 0
    private var chunkHasVoice = false

    init(chunkSeconds: Double = 2.4, overlapSeconds: Double = 0.35, minPauseFlushSeconds: Double = 1.1) {
        self.targetChunkBytes = Int(chunkSeconds * Double(bytesPerSecond))
        self.overlapBytes = Int(overlapSeconds * Double(bytesPerSecond))
        self.minPauseFlushBytes = Int(minPauseFlushSeconds * Double(bytesPerSecond))
    }

    func append(pcm16Data: Data) -> Data? {
        guard !pcm16Data.isEmpty else { return nil }
        let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: pcm16Data)
        if rms >= silenceRMSThreshold {
            chunkHasVoice = true
            trailingSilentChunks = 0
        } else {
            trailingSilentChunks += 1
        }

        buffer.append(pcm16Data)

        let shouldFlushOnPause = chunkHasVoice && buffer.count >= minPauseFlushBytes && trailingSilentChunks >= 4
        let shouldFlushOnFull = buffer.count >= targetChunkBytes

        guard shouldFlushOnPause || shouldFlushOnFull else {
            return nil
        }

        defer {
            if buffer.count > overlapBytes {
                buffer = Data(buffer.suffix(overlapBytes))
            } else {
                buffer.removeAll(keepingCapacity: true)
            }
            chunkHasVoice = false
            trailingSilentChunks = 0
        }

        guard chunkHasVoice else {
            // Drop pure silence without hitting the translation API
            buffer.removeAll(keepingCapacity: true)
            return nil
        }

        return buffer
    }

    func reset() {
        buffer.removeAll(keepingCapacity: false)
        chunkHasVoice = false
        trailingSilentChunks = 0
    }
}
