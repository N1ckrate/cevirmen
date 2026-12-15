import AVFoundation
import AVKit
import CoreMedia
import Foundation
import UIKit

/// Drives native iOS Picture-in-Picture floating subtitles over YouTube, Safari, Twitch, or any app
/// by rendering subtitle frames into an `AVSampleBufferDisplayLayer`.
@MainActor
final class PiPSubtitleController: NSObject, ObservableObject {
    @Published private(set) var isPiPActive: Bool = false
    @Published private(set) var isPiPPossible: Bool = false
    @Published private(set) var pipErrorMessage: String?

    let displayLayer = AVSampleBufferDisplayLayer()

    private let renderer = SubtitleFrameRenderer()
    private var pipController: AVPictureInPictureController?
    private var refreshTimer: Timer?
    private var isPaused: Bool = false

    private var currentTranslatedText: String = ""
    private var currentOriginalText: String = ""
    private var currentDetectedLang: String = "OTO"
    private var currentTargetLang: String = "TR"
    private var currentEngineBadge: String = "Gemini"
    private var currentStyle: SubtitleStyleConfig = SubtitleStyleConfig.load()
    private var lastSubtitleChangedAt: Date = Date()

    override init() {
        super.init()
        configureDisplayLayer()
        setupPiPController()
        renderFrameNow()
    }

    private func configureDisplayLayer() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1.0).cgColor

        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )
        if let timebase {
            CMTimebaseSetTime(timebase, time: .zero)
            CMTimebaseSetRate(timebase, rate: 1.0)
            displayLayer.controlTimebase = timebase
        }
    }

    private func setupPiPController() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }

        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.requiresLinearPlayback = true
        self.pipController = controller
        self.isPiPPossible = true
    }

    func startHeartbeat() {
        guard refreshTimer == nil else { return }
        AudioSessionManager.shared.configure(for: .broadcastAndPiP)
        renderFrameNow()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.renderFrameNow()
            }
        }
    }

    func stopHeartbeat() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func updateSubtitle(
        translated: String,
        original: String,
        detectedLanguage: String,
        targetLanguage: String,
        engineBadge: String
    ) {
        if translated != currentTranslatedText {
            lastSubtitleChangedAt = Date()
        }
        currentTranslatedText = translated
        currentOriginalText = original
        currentDetectedLang = detectedLanguage
        currentTargetLang = targetLanguage
        currentEngineBadge = engineBadge
        renderFrameNow()
    }

    func updateStyle(_ style: SubtitleStyleConfig) {
        currentStyle = style
        renderFrameNow()
    }

    func startPictureInPicture() {
        pipErrorMessage = nil
        AudioSessionManager.shared.configure(for: .broadcastAndPiP)
        startHeartbeat()
        renderFrameNow()

        guard let pipController else {
            pipErrorMessage = "Bu cihazda Picture-in-Picture desteklenmiyor."
            return
        }

        if !pipController.isPictureInPictureActive {
            // Brief yield so the displayLayer flushes at least one live video frame before PiP handoff
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.renderFrameNow()
                self?.pipController?.startPictureInPicture()
            }
        }
    }

    func stopPictureInPicture() {
        pipController?.stopPictureInPicture()
        stopHeartbeat()
        isPiPActive = false
    }

    private func renderFrameNow() {
        let bufferRenderer = displayLayer.sampleBufferRenderer
        if bufferRenderer.status == .failed {
            bufferRenderer.flush()
        }
        guard bufferRenderer.isReadyForMoreMediaData else { return }

        let fadeAlpha: CGFloat
        if currentStyle.enableFadeTransitions {
            let elapsed = Date().timeIntervalSince(lastSubtitleChangedAt)
            fadeAlpha = CGFloat(min(1.0, max(0.18, elapsed / 0.24)))
        } else {
            fadeAlpha = 1.0
        }

        let now = CMClockGetTime(CMClockGetHostTimeClock())
        if let sampleBuffer = renderer.renderSampleBuffer(
            translatedText: currentTranslatedText,
            originalText: currentOriginalText,
            detectedLanguage: currentDetectedLang,
            targetLanguage: currentTargetLang,
            engineBadge: currentEngineBadge,
            style: currentStyle,
            fadeAlpha: fadeAlpha,
            presentationTime: now
        ) {
            bufferRenderer.enqueue(sampleBuffer)
        }
    }
}

extension PiPSubtitleController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            self.pipErrorMessage = nil
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.isPiPActive = false
            self.pipErrorMessage = "PiP başlatılamadı: \(error.localizedDescription)"
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
        }
    }
}

extension PiPSubtitleController: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in
            self.isPaused = !playing
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        Task { @MainActor in
            self.renderFrameNow()
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime) async {
        // Live subtitle stream — seek is intentionally a no-op
    }
}
