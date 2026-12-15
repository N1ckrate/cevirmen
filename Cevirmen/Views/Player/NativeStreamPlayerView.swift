import AVFoundation
import AVKit
import SwiftUI

/// Native `.mp4` / `.m3u8` stream controller pairing `AVPlayer` with `AVPlayerAudioTap`
/// (`MTAudioProcessingTap`) so direct video audio streams seamlessly into the translation engine.
@MainActor
final class NativeStreamPlayerController: ObservableObject {
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var isPaused: Bool = true
    @Published var playbackRate: Double = 1.0
    @Published var statusText: String = "Doğrudan akış hazır"

    nonisolated(unsafe) let player = AVPlayer()
    var onPCM16Audio: ((Data, Float, TimeInterval) -> Void)?

    private let audioTap = AVPlayerAudioTap()
    nonisolated(unsafe) private var timeObserverToken: Any?

    init() {
        audioTap.onPCMData = { [weak self] pcmData, rms in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onPCM16Audio?(pcmData, rms, self.currentTime)
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if time.isNumeric {
                    self.currentTime = time.seconds
                }
                if let dur = self.player.currentItem?.duration, dur.isNumeric {
                    self.duration = dur.seconds
                }
                self.isPaused = self.player.timeControlStatus != .playing
            }
        }
    }

    deinit {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
    }

    func load(urlString: String) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        AudioSessionManager.shared.configure(for: .embeddedPlayer)

        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        statusText = "MTAudioProcessingTap ile canlı ses yakalanıyor"

        Task {
            await audioTap.attach(to: item)
        }

        player.play()
        player.rate = Float(playbackRate)
        isPaused = false
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPaused = true
    }

    func seek(to seconds: TimeInterval) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(by delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    func setPlaybackRate(_ rate: Double) {
        playbackRate = rate
        if !isPaused {
            player.rate = Float(rate)
        }
    }

    func togglePlayPause() {
        if isPaused {
            player.play()
            player.rate = Float(playbackRate)
            isPaused = false
        } else {
            player.pause()
            isPaused = true
        }
    }
}

struct NativeAVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }
}

final class PlayerLayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
