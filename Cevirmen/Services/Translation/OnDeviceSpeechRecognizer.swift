import AVFoundation
import Foundation
import Speech

/// On-device streaming Speech-to-Text recognizer powered by Apple's `SFSpeechRecognizer`.
/// Accepts raw 16 kHz Int16 PCM buffers from Broadcast, Microphone, Web Audio, or AVPlayer tap.
final class OnDeviceSpeechRecognizer {
    enum SpeechError: LocalizedError {
        case permissionDenied
        case recognizerUnavailable(String)

        var errorDescription: String? {
            switch self {
            case .permissionDenied:
                return "Konuşma tanıma izni verilmedi. Ayarlar > Çevirmen'den izin verebilirsiniz."
            case .recognizerUnavailable(let locale):
                return "Bu dil (\(locale)) için cihaz içi konuşma tanıma şu anda kullanılamıyor."
            }
        }
    }

    var onTranscription: ((String, Bool) -> Void)?
    var onError: ((Error) -> Void)?

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var currentLocaleID = "en-US"
    private var isRunning = false
    private var lastReportedText = ""
    private var lastFinalizedLength = 0
    private var sessionStartDate = Date()
    private var settleTimer: DispatchWorkItem?
    private let queue = DispatchQueue(label: "com.cevirmen.speech.ondevice", qos: .userInitiated)

    func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func start(localeIdentifier: String) async throws {
        let authorized = await requestAuthorization()
        guard authorized else { throw SpeechError.permissionDenied }

        currentLocaleID = localeIdentifier
        try startSession(localeIdentifier: localeIdentifier)
    }

    func appendPCM16(_ pcm16Data: Data) {
        guard isRunning, !pcm16Data.isEmpty else { return }
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            // Refresh before Apple's ~55s continuous recognition cap
            if Date().timeIntervalSince(self.sessionStartDate) > 50 {
                try? self.restartSession()
            }
            if let buffer = PCMWavEncoder.makeSpeechBuffer(from: pcm16Data) {
                self.recognitionRequest?.append(buffer)
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            self.settleTimer?.cancel()
            self.settleTimer = nil
            self.recognitionRequest?.endAudio()
            self.recognitionTask?.cancel()
            self.recognitionRequest = nil
            self.recognitionTask = nil
            self.lastReportedText = ""
            self.lastFinalizedLength = 0
        }
    }

    private func restartSession() throws {
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        lastReportedText = ""
        lastFinalizedLength = 0
        try startSession(localeIdentifier: currentLocaleID)
    }

    private func startSession(localeIdentifier: String) throws {
        let locale = Locale(identifier: localeIdentifier)
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw SpeechError.recognizerUnavailable(localeIdentifier)
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        self.speechRecognizer = recognizer
        self.recognitionRequest = request
        self.sessionStartDate = Date()
        self.isRunning = true

        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self, self.isRunning else { return }

            if let result {
                let fullText = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                let deltaText = self.extractLatestPhrase(from: fullText)

                if !deltaText.isEmpty && deltaText != self.lastReportedText {
                    self.lastReportedText = deltaText
                    self.onTranscription?(deltaText, result.isFinal)
                    self.schedulePauseCommit(for: deltaText, fullLength: fullText.count)
                }

                if result.isFinal {
                    self.settleTimer?.cancel()
                    self.lastFinalizedLength = 0
                    self.lastReportedText = ""
                    self.queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                        guard let self, self.isRunning else { return }
                        try? self.restartSession()
                    }
                }
            }

            if let error {
                let nsError = error as NSError
                // Ignore benign cancellation codes during clean restart
                if nsError.code != 216 && nsError.code != 1110 {
                    self.onError?(error)
                }
                if self.isRunning {
                    self.queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                        guard let self, self.isRunning else { return }
                        try? self.restartSession()
                    }
                }
            }
        }
    }

    private func extractLatestPhrase(from fullText: String) -> String {
        guard fullText.count > lastFinalizedLength else { return fullText }
        let startIdx = fullText.index(fullText.startIndex, offsetBy: lastFinalizedLength)
        return String(fullText[startIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func schedulePauseCommit(for phrase: String, fullLength: Int) {
        settleTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            self.lastFinalizedLength = fullLength
            self.onTranscription?(phrase, true)
        }
        settleTimer = work
        queue.asyncAfter(deadline: .now() + 1.15, execute: work)
    }
}
