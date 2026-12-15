import AVFoundation
import Foundation

enum AudioSessionProfile {
    case broadcastAndPiP
    case ambientMicrophone
    case embeddedPlayer
}

/// Manages `AVAudioSession` categories and a zero-amplitude background audio keep-alive loop
/// so Çevirmen stays alive while translating ReplayKit audio in the background over other apps.
@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    private var keepAliveEngine: AVAudioEngine?
    private var keepAlivePlayer: AVAudioPlayerNode?
    private var isKeepAliveRunning = false

    private init() {}

    func configure(for profile: AudioSessionProfile) {
        let session = AVAudioSession.sharedInstance()
        do {
            switch profile {
            case .broadcastAndPiP:
                try session.setCategory(
                    .playback,
                    mode: .moviePlayback,
                    options: [.mixWithOthers]
                )
            case .ambientMicrophone:
                try session.setCategory(
                    .playAndRecord,
                    mode: .voiceChat,
                    options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
                )
                try? session.setPreferredSampleRate(AppGroupConfig.targetSampleRate)
                try? session.setPreferredIOBufferDuration(0.02)
            case .embeddedPlayer:
                try session.setCategory(
                    .playback,
                    mode: .moviePlayback,
                    options: []
                )
            }
            try session.setActive(true, options: [])
        } catch {
            print("[AudioSessionManager] Configuration error: \(error.localizedDescription)")
        }
    }

    /// Starts a silent inaudible audio buffer loop so iOS `UIBackgroundModes: audio` keeps
    /// the app process awake while translating ReplayKit Broadcast audio over YouTube/Safari/Twitch.
    func startBackgroundKeepAlive() {
        guard !isKeepAliveRunning else { return }
        configure(for: .broadcastAndPiP)

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        guard let silenceBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000) else { return }
        silenceBuffer.frameLength = 16_000
        if let channel = silenceBuffer.floatChannelData?[0] {
            memset(channel, 0, Int(silenceBuffer.frameLength) * MemoryLayout<Float>.size)
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.0001

        do {
            try engine.start()
            player.scheduleBuffer(silenceBuffer, at: nil, options: .loops, completionHandler: nil)
            player.play()
            self.keepAliveEngine = engine
            self.keepAlivePlayer = player
            self.isKeepAliveRunning = true
        } catch {
            print("[AudioSessionManager] Keep-alive start error: \(error.localizedDescription)")
        }
    }

    func stopBackgroundKeepAlive() {
        keepAlivePlayer?.stop()
        keepAliveEngine?.stop()
        keepAlivePlayer = nil
        keepAliveEngine = nil
        isKeepAliveRunning = false
    }

    func deactivate() {
        stopBackgroundKeepAlive()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
