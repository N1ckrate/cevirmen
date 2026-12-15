import AVFoundation
import CoreMedia
import Foundation
import MediaToolbox

/// Attaches an `MTAudioProcessingTap` directly onto an `AVPlayerItem` (.mp4 / .m3u8)
/// to stream live 16 kHz mono Int16 PCM buffers into Çevirmen's translation engine without screen recording.
final class AVPlayerAudioTap {
    var onPCMData: ((Data, Float) -> Void)?

    private var processingFormat = AudioStreamBasicDescription()
    private let callbackQueue = DispatchQueue(label: "com.cevirmen.avplayer.audiotap", qos: .userInteractive)

    func attach(to playerItem: AVPlayerItem) async {
        do {
            let audioTracks = try await playerItem.asset.loadTracks(withMediaType: .audio)
            guard let audioTrack = audioTracks.first else { return }

            let retainedSelf = Unmanaged.passRetained(self)
            var callbacks = MTAudioProcessingTapCallbacks(
                version: kMTAudioProcessingTapCallbacksVersion_0,
                clientInfo: retainedSelf.toOpaque(),
                init: { _, clientInfo, tapStorageOut in
                    tapStorageOut.pointee = clientInfo
                },
                finalize: { tap in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    Unmanaged<AVPlayerAudioTap>.fromOpaque(storage).release()
                },
                prepare: { tap, _, processingFormat in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    let instance = Unmanaged<AVPlayerAudioTap>.fromOpaque(storage).takeUnretainedValue()
                    instance.processingFormat = processingFormat.pointee
                },
                unprepare: { _ in },
                process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                    let status = MTAudioProcessingTapGetSourceAudio(
                        tap,
                        numberFrames,
                        bufferListInOut,
                        flagsOut,
                        nil,
                        numberFramesOut
                    )
                    guard status == noErr, numberFramesOut.pointee > 0 else { return }

                    let storage = MTAudioProcessingTapGetStorage(tap)
                    let instance = Unmanaged<AVPlayerAudioTap>.fromOpaque(storage).takeUnretainedValue()
                    instance.handleAudioBuffers(
                        bufferList: bufferListInOut,
                        frameCount: Int(numberFramesOut.pointee)
                    )
                }
            )

            var tapOut: Unmanaged<MTAudioProcessingTap>?
            let createStatus = MTAudioProcessingTapCreate(
                kCFAllocatorDefault,
                &callbacks,
                kMTAudioProcessingTapCreationFlag_PostEffects,
                &tapOut
            )

            guard createStatus == noErr, let createdTap = tapOut else {
                retainedSelf.release()
                return
            }

            let params = AVMutableAudioMixInputParameters(track: audioTrack)
            params.audioTapProcessor = createdTap.takeRetainedValue()

            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = [params]

            await MainActor.run {
                playerItem.audioMix = audioMix
            }
        } catch {
            print("[AVPlayerAudioTap] Audio track tap unavailable: \(error.localizedDescription)")
        }
    }

    private func handleAudioBuffers(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard frameCount > 0, processingFormat.mSampleRate > 0 else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard !buffers.isEmpty else { return }

        let isFloat = (processingFormat.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (processingFormat.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let channels = max(1, Int(processingFormat.mChannelsPerFrame))
        let sampleRate = processingFormat.mSampleRate

        var mono = [Float](repeating: 0, count: frameCount)

        if isFloat {
            if isNonInterleaved {
                let activeChannels = min(channels, buffers.count)
                for c in 0..<activeChannels {
                    guard let rawPtr = buffers[c].mData else { continue }
                    let samples = rawPtr.assumingMemoryBound(to: Float.self)
                    let count = min(frameCount, Int(buffers[c].mDataByteSize) / MemoryLayout<Float>.size)
                    for i in 0..<count {
                        mono[i] += samples[i] / Float(activeChannels)
                    }
                }
            } else if let rawPtr = buffers[0].mData {
                let samples = rawPtr.assumingMemoryBound(to: Float.self)
                let totalFloats = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
                let safeFrames = min(frameCount, totalFloats / channels)
                for i in 0..<safeFrames {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += samples[i * channels + c]
                    }
                    mono[i] = sum / Float(channels)
                }
            }
        } else {
            // Int16 fallback
            let scale = 1.0 / Float(Int16.max)
            if isNonInterleaved {
                let activeChannels = min(channels, buffers.count)
                for c in 0..<activeChannels {
                    guard let rawPtr = buffers[c].mData else { continue }
                    let samples = rawPtr.assumingMemoryBound(to: Int16.self)
                    let count = min(frameCount, Int(buffers[c].mDataByteSize) / MemoryLayout<Int16>.size)
                    for i in 0..<count {
                        mono[i] += (Float(samples[i]) * scale) / Float(activeChannels)
                    }
                }
            } else if let rawPtr = buffers[0].mData {
                let samples = rawPtr.assumingMemoryBound(to: Int16.self)
                let totalInts = Int(buffers[0].mDataByteSize) / MemoryLayout<Int16>.size
                let safeFrames = min(frameCount, totalInts / channels)
                for i in 0..<safeFrames {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += Float(samples[i * channels + c]) * scale
                    }
                    mono[i] = sum / Float(channels)
                }
            }
        }

        let pcm16 = mono.withUnsafeBufferPointer { ptr -> Data in
            guard let base = ptr.baseAddress else { return Data() }
            return PCMWavEncoder.resampleFloat32ToPCM16(
                samples: base,
                frameCount: frameCount,
                sourceSampleRate: sampleRate
            )
        }

        guard !pcm16.isEmpty else { return }
        let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: pcm16)
        callbackQueue.async { [weak self] in
            self?.onPCMData?(pcm16, rms)
        }
    }
}
