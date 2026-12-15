import AVFoundation
import Foundation

/// Captures external room audio (TV, PC, or in-person speech) via the device microphone
/// using `AVAudioSession.Mode.voiceChat` for Apple's hardware voice isolation and noise suppression.
final class AmbientMicrophoneCapturer {
    enum CaptureError: LocalizedError {
        case permissionDenied
        case engineFailed(String)

        var errorDescription: String? {
            switch self {
            case .permissionDenied:
                return "Mikrofon izni verilmedi. Lütfen Ayarlar > Çevirmen bölümünden mikrofon erişimini açın."
            case .engineFailed(let msg):
                return "Mikrofon başlatılamadı: \(msg)"
            }
        }
    }

    var onPCMData: ((Data, Float) -> Void)?

    private var audioEngine: AVAudioEngine?
    private(set) var isCapturing = false

    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    @MainActor
    func start() async throws {
        guard !isCapturing else { return }

        let granted = await requestPermission()
        guard granted else {
            throw CaptureError.permissionDenied
        }

        AudioSessionManager.shared.configure(for: .ambientMicrophone)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        try? inputNode.setVoiceProcessingEnabled(true)

        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw CaptureError.engineFailed("Geçersiz ses giriş biçimi.")
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let pcm16 = PCMWavEncoder.convertBufferToPCM16(buffer)
            guard !pcm16.isEmpty else { return }
            let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: pcm16)
            self.onPCMData?(pcm16, rms)
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isCapturing = true
        } catch {
            inputNode.removeTap(onBus: 0)
            throw CaptureError.engineFailed(error.localizedDescription)
        }
    }

    @MainActor
    func stop() {
        guard isCapturing else { return }
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        isCapturing = false
    }
}
