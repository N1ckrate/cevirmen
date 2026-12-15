import AVFoundation
import CoreMedia
import Foundation
import ReplayKit

/// Ultra-lean ReplayKit Broadcast Upload Extension (`CevirmenBroadcastExtension`) designed to stay
/// well below iOS's 50 MB extension RAM ceiling.
/// Captures internal device audio (`RPSampleBufferType.audioApp`) from YouTube, Safari, Twitch,
/// Kick, Netflix, or any app, converts big-endian/float LPCM to 16 kHz mono little-endian Int16 PCM,
/// writes into the shared App Group ring buffer, and signals the main app via Darwin IPC.
final class SampleHandler: RPBroadcastSampleHandler {
    private var ringBuffer: SharedAudioRingBuffer?
    private var stopObserverToken: UUID?
    private var lastNotifyTime: CFTimeInterval = 0
    private var lastHeartbeatTime: CFTimeInterval = 0

    // Pre-allocated scratch buffers to prevent per-frame heap allocations inside audio callbacks
    private var monoScratch = [Float](repeating: 0, count: 4096)
    private var outPCMScratch = [Int16](repeating: 0, count: 2048)

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        ringBuffer = SharedAudioRingBuffer()
        ringBuffer?.reset(
            sampleRate: UInt32(AppGroupConfig.targetSampleRate),
            channels: AppGroupConfig.targetChannels
        )

        if let defaults = AppGroupConfig.sharedDefaults {
            defaults.set(true, forKey: AppGroupConfig.DefaultsKeys.isBroadcastActive)
            defaults.set(false, forKey: AppGroupConfig.DefaultsKeys.broadcastStopRequested)
            defaults.set(Date().timeIntervalSince1970, forKey: AppGroupConfig.DefaultsKeys.broadcastStartTimestamp)
            defaults.set(Date().timeIntervalSince1970, forKey: AppGroupConfig.DefaultsKeys.broadcastLastHeartbeat)
            defaults.synchronize()
        }

        stopObserverToken = DarwinNotificationCenter.shared.addObserver(for: AppGroupConfig.Notifications.requestStopBroadcast) { [weak self] in
            self?.finishGracefully()
        }

        DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.broadcastStarted)
    }

    override func broadcastPaused() {
        // Maintain IPC connection; main app simply receives silence while paused
    }

    override func broadcastResumed() {
        updateHeartbeatIfNeeded(force: true)
    }

    override func broadcastFinished() {
        cleanupAndNotifyStopped()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // Check stop flag periodically in case Darwin notification arrived during transition
        if AppGroupConfig.sharedDefaults?.bool(forKey: AppGroupConfig.DefaultsKeys.broadcastStopRequested) == true {
            finishGracefully()
            return
        }

        switch sampleBufferType {
        case .audioApp:
            forwardAudioSampleBuffer(sampleBuffer)
        case .audioMic:
            if AppGroupConfig.sharedDefaults?.bool(forKey: AppGroupConfig.DefaultsKeys.includeMicrophoneInBroadcast) == true {
                forwardAudioSampleBuffer(sampleBuffer)
            }
        case .video:
            // Deliberately ignored — we only need internal app audio, keeping CPU & RAM minimal
            updateHeartbeatIfNeeded(force: false)
        @unknown default:
            break
        }
    }

    private func forwardAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let ringBuffer,
              let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return
        }

        let asbd = asbdPtr.pointee
        let sourceRate = asbd.mSampleRate
        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let bitsPerChannel = Int(asbd.mBitsPerChannel)
        guard sourceRate > 0 else { return }

        var blockBuffer: CMBlockBuffer?
        var audioBufferListSize = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &audioBufferListSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard audioBufferListSize > 0 else { return }

        let rawABL = UnsafeMutableRawPointer.allocate(
            byteCount: audioBufferListSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawABL.deallocate() }
        let ablPtr = rawABL.assumingMemoryBound(to: AudioBufferList.self)

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: audioBufferListSize,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard !buffers.isEmpty else { return }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isBigEndian = (asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return }

        if monoScratch.count < frameCount {
            monoScratch = [Float](repeating: 0, count: frameCount)
        }

        if isFloat && bitsPerChannel == 32 {
            extractFloat32(buffers: buffers, frameCount: frameCount, channels: channels, nonInterleaved: isNonInterleaved)
        } else if !isFloat && bitsPerChannel == 16 {
            extractInt16(buffers: buffers, frameCount: frameCount, channels: channels, nonInterleaved: isNonInterleaved, bigEndian: isBigEndian)
        } else if !isFloat && bitsPerChannel == 32 {
            extractInt32(buffers: buffers, frameCount: frameCount, channels: channels, nonInterleaved: isNonInterleaved, bigEndian: isBigEndian)
        } else {
            return
        }

        // Linear downsample to 16 kHz mono Int16 little-endian
        let ratio = sourceRate / AppGroupConfig.targetSampleRate
        let outFrames = max(1, Int(Double(frameCount) / ratio))
        if outPCMScratch.count < outFrames {
            outPCMScratch = [Int16](repeating: 0, count: outFrames)
        }

        for i in 0..<outFrames {
            let srcPos = Double(i) * ratio
            let idx0 = min(Int(srcPos), frameCount - 1)
            let idx1 = min(idx0 + 1, frameCount - 1)
            let frac = Float(srcPos - Double(idx0))
            let sample = monoScratch[idx0] * (1.0 - frac) + monoScratch[idx1] * frac
            let clamped = max(-1.0, min(1.0, sample))
            outPCMScratch[i] = Int16(clamped * Float(Int16.max))
        }

        outPCMScratch.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            ringBuffer.write(bytes: base, count: outFrames * MemoryLayout<Int16>.size)
        }

        let now = CFAbsoluteTimeGetCurrent()
        if now - lastNotifyTime >= 0.05 {
            lastNotifyTime = now
            DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.audioDataAvailable)
        }
        updateHeartbeatIfNeeded(force: false)
    }

    private func extractFloat32(
        buffers: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        channels: Int,
        nonInterleaved: Bool
    ) {
        if nonInterleaved {
            for i in 0..<frameCount { monoScratch[i] = 0 }
            let chCount = min(channels, buffers.count)
            let inv = 1.0 / Float(max(1, chCount))
            for c in 0..<chCount {
                guard let mData = buffers[c].mData else { continue }
                let ptr = mData.assumingMemoryBound(to: Float.self)
                let count = min(frameCount, Int(buffers[c].mDataByteSize) / MemoryLayout<Float>.size)
                for i in 0..<count {
                    monoScratch[i] += ptr[i] * inv
                }
            }
        } else if let mData = buffers[0].mData {
            let ptr = mData.assumingMemoryBound(to: Float.self)
            let totalSamples = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
            let safeFrames = min(frameCount, totalSamples / channels)
            let inv = 1.0 / Float(channels)
            for i in 0..<safeFrames {
                var sum: Float = 0
                let base = i * channels
                for c in 0..<channels {
                    sum += ptr[base + c]
                }
                monoScratch[i] = sum * inv
            }
        }
    }

    private func extractInt16(
        buffers: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        channels: Int,
        nonInterleaved: Bool,
        bigEndian: Bool
    ) {
        let scale: Float = 1.0 / Float(Int16.max)
        if nonInterleaved {
            for i in 0..<frameCount { monoScratch[i] = 0 }
            let chCount = min(channels, buffers.count)
            let inv = scale / Float(max(1, chCount))
            for c in 0..<chCount {
                guard let mData = buffers[c].mData else { continue }
                let ptr = mData.assumingMemoryBound(to: Int16.self)
                let count = min(frameCount, Int(buffers[c].mDataByteSize) / MemoryLayout<Int16>.size)
                for i in 0..<count {
                    let raw = ptr[i]
                    let hostVal = bigEndian ? Int16(bigEndian: raw) : Int16(littleEndian: raw)
                    monoScratch[i] += Float(hostVal) * inv
                }
            }
        } else if let mData = buffers[0].mData {
            let ptr = mData.assumingMemoryBound(to: Int16.self)
            let totalSamples = Int(buffers[0].mDataByteSize) / MemoryLayout<Int16>.size
            let safeFrames = min(frameCount, totalSamples / channels)
            let inv = scale / Float(channels)
            for i in 0..<safeFrames {
                var sum: Float = 0
                let base = i * channels
                for c in 0..<channels {
                    let raw = ptr[base + c]
                    let hostVal = bigEndian ? Int16(bigEndian: raw) : Int16(littleEndian: raw)
                    sum += Float(hostVal)
                }
                monoScratch[i] = sum * inv
            }
        }
    }

    private func extractInt32(
        buffers: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        channels: Int,
        nonInterleaved: Bool,
        bigEndian: Bool
    ) {
        let scale: Float = 1.0 / Float(Int32.max)
        if nonInterleaved {
            for i in 0..<frameCount { monoScratch[i] = 0 }
            let chCount = min(channels, buffers.count)
            let inv = scale / Float(max(1, chCount))
            for c in 0..<chCount {
                guard let mData = buffers[c].mData else { continue }
                let ptr = mData.assumingMemoryBound(to: Int32.self)
                let count = min(frameCount, Int(buffers[c].mDataByteSize) / MemoryLayout<Int32>.size)
                for i in 0..<count {
                    let raw = ptr[i]
                    let hostVal = bigEndian ? Int32(bigEndian: raw) : Int32(littleEndian: raw)
                    monoScratch[i] += Float(hostVal) * inv
                }
            }
        } else if let mData = buffers[0].mData {
            let ptr = mData.assumingMemoryBound(to: Int32.self)
            let totalSamples = Int(buffers[0].mDataByteSize) / MemoryLayout<Int32>.size
            let safeFrames = min(frameCount, totalSamples / channels)
            let inv = scale / Float(channels)
            for i in 0..<safeFrames {
                var sum: Float = 0
                let base = i * channels
                for c in 0..<channels {
                    let raw = ptr[base + c]
                    let hostVal = bigEndian ? Int32(bigEndian: raw) : Int32(littleEndian: raw)
                    sum += Float(hostVal)
                }
                monoScratch[i] = sum * inv
            }
        }
    }

    private func updateHeartbeatIfNeeded(force: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        if force || (now - lastHeartbeatTime >= 1.5) {
            lastHeartbeatTime = now
            AppGroupConfig.sharedDefaults?.set(Date().timeIntervalSince1970, forKey: AppGroupConfig.DefaultsKeys.broadcastLastHeartbeat)
        }
    }

    private func finishGracefully() {
        cleanupAndNotifyStopped()
        let info = [NSLocalizedDescriptionKey: "Çevirmen canlı ses yakalama kullanıcı tarafından durduruldu."]
        finishBroadcastWithError(NSError(domain: "com.cevirmen.broadcast", code: 0, userInfo: info))
    }

    private func cleanupAndNotifyStopped() {
        if let token = stopObserverToken {
            DarwinNotificationCenter.shared.removeObserver(name: AppGroupConfig.Notifications.requestStopBroadcast, token: token)
            stopObserverToken = nil
        }

        if let defaults = AppGroupConfig.sharedDefaults {
            defaults.set(false, forKey: AppGroupConfig.DefaultsKeys.isBroadcastActive)
            defaults.set(false, forKey: AppGroupConfig.DefaultsKeys.broadcastStopRequested)
            defaults.synchronize()
        }

        DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.broadcastStopped)
    }
}
