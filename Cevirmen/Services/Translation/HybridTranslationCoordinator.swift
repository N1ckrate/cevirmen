import Foundation
import Network

/// Coordinates hybrid live translation across Google Gemini Live WebSocket,
/// Gemini 2.5 Flash HTTP SSE streaming, and Apple On-Device Speech + Offline Translation,
/// with automatic offline fallback on network drop and real-time latency measurement.
@MainActor
final class HybridTranslationCoordinator: ObservableObject {
    @Published private(set) var isOnline: Bool = true
    @Published private(set) var activeEngineLabel: String = TranslationEngineMode.geminiFlashStreaming.shortBadge
    @Published private(set) var isUsingOfflineFallback: Bool = false
    @Published private(set) var detectedLanguageCode: String = "OTO"
    @Published private(set) var lastLatencyMs: Int = 0
    @Published private(set) var statusBannerMessage: String?

    var onSubtitleUpdate: ((LiveSubtitleLine) -> Void)?

    private let geminiLive = GeminiLiveClient()
    private let geminiStreaming = GeminiStreamingClient()
    private let speechRecognizer = OnDeviceSpeechRecognizer()
    private let chunker = OverlappingAudioChunker()
    private let offlineBridge: AppleOfflineTranslationBridge

    nonisolated(unsafe) private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.cevirmen.network.monitor")

    private var preferences = TranslationPreferences.load()
    private var recentTranslatedLines: [String] = []
    private var isRunning = false
    private var activeFlashTask: Task<Void, Never>?
    private var sessionStartTime = Date()
    private var effectiveMode: TranslationEngineMode = .geminiFlashStreaming

    init(offlineBridge: AppleOfflineTranslationBridge) {
        self.offlineBridge = offlineBridge
        startNetworkMonitoring()
        wireCallbacks()
    }

    deinit {
        pathMonitor.cancel()
    }

    func updatePreferences(_ newPreferences: TranslationPreferences) {
        self.preferences = newPreferences
        offlineBridge.configurePair(
            sourceCode: newPreferences.sourceLanguageCode,
            targetCode: newPreferences.targetLanguageCode
        )
        if isRunning {
            Task { await reconfigureEngineIfNeeded() }
        } else {
            activeEngineLabel = resolveEffectiveMode().shortBadge
        }
    }

    func startSession(preferences: TranslationPreferences) async {
        self.preferences = preferences
        self.sessionStartTime = Date()
        self.recentTranslatedLines.removeAll()
        self.chunker.reset()
        self.isRunning = true
        self.statusBannerMessage = nil

        await activateResolvedEngine()
    }

    func stopSession() {
        isRunning = false
        activeFlashTask?.cancel()
        activeFlashTask = nil
        geminiLive.disconnect()
        speechRecognizer.stop()
        chunker.reset()
    }

    /// Feeds raw 16 kHz mono Int16 PCM audio from Broadcast, Microphone, Web Audio, or AVPlayer tap.
    func ingestPCM16(_ pcm16Data: Data, timestampOverride: TimeInterval? = nil) {
        guard isRunning, !pcm16Data.isEmpty else { return }

        switch effectiveMode {
        case .geminiLive:
            geminiLive.sendPCM16Audio(pcm16Data)

        case .geminiFlashStreaming:
            if let chunkPCM = chunker.append(pcm16Data: pcm16Data) {
                let wav = PCMWavEncoder.wrapPCM16AsWAV(pcmData: chunkPCM)
                let ts = timestampOverride ?? Date().timeIntervalSince(sessionStartTime)
                dispatchFlashAudioChunk(wavData: wav, timestamp: ts)
            }

        case .offlineApple:
            speechRecognizer.appendPCM16(pcm16Data)
        }
    }

    /// Translates extracted caption text immediately (used by Direct Link `WKWebView` caption extractor).
    func translateCaptionText(_ text: String, timestamp: TimeInterval) async -> LiveSubtitleLine? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let mode = resolveEffectiveMode()
        let start = Date()

        if mode != .offlineApple {
            let apiKey = KeychainManager.shared.loadGeminiAPIKey()
            if !apiKey.isEmpty {
                do {
                    if let result = try await geminiStreaming.translateSingleText(
                        text: trimmed,
                        preferences: preferences,
                        recentContext: recentTranslatedLines,
                        apiKey: apiKey
                    ) {
                        recordContext(result.translatedText)
                        lastLatencyMs = result.latencyMs
                        detectedLanguageCode = result.detectedLanguageCode
                        return LiveSubtitleLine(
                            timestampSeconds: timestamp,
                            originalText: result.originalText,
                            translatedText: result.translatedText,
                            detectedLanguageCode: result.detectedLanguageCode,
                            latencyMs: result.latencyMs,
                            isPartial: false
                        )
                    }
                } catch {
                    if !preferences.autoFallbackToOffline {
                        statusBannerMessage = error.localizedDescription
                        return nil
                    }
                }
            }
        }

        // Offline Apple Translation fallback
        do {
            let translated = try await offlineBridge.translate(
                trimmed,
                sourceCode: preferences.sourceLanguageCode,
                targetCode: preferences.targetLanguageCode
            )
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            lastLatencyMs = latency
            recordContext(translated)
            return LiveSubtitleLine(
                timestampSeconds: timestamp,
                originalText: trimmed,
                translatedText: translated,
                detectedLanguageCode: preferences.sourceLanguage.shortTag,
                latencyMs: latency,
                isPartial: false
            )
        } catch {
            statusBannerMessage = error.localizedDescription
            return nil
        }
    }

    /// Batch-translates YouTube/WebVTT caption cues for instant zero-lag playback sync.
    func translateCaptionBatch(_ cues: [TimedCaptionCue]) async -> [UUID: String] {
        guard !cues.isEmpty else { return [:] }
        let mode = resolveEffectiveMode()
        let apiKey = KeychainManager.shared.loadGeminiAPIKey()

        if mode != .offlineApple, !apiKey.isEmpty {
            do {
                let start = Date()
                let map = try await geminiStreaming.translateCaptionBatch(
                    cues: cues,
                    preferences: preferences,
                    apiKey: apiKey
                )
                lastLatencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
                return map
            } catch {
                if !preferences.autoFallbackToOffline {
                    statusBannerMessage = error.localizedDescription
                    return [:]
                }
            }
        }

        // Offline batch fallback
        var results: [UUID: String] = [:]
        for cue in cues {
            if let translated = try? await offlineBridge.translate(
                cue.originalText,
                sourceCode: preferences.sourceLanguageCode,
                targetCode: preferences.targetLanguageCode
            ) {
                results[cue.id] = translated
            }
        }
        return results
    }

    // MARK: - Helpers (API Test, Summary, Vocabulary)

    func testGeminiConnection(apiKey: String) async throws -> Int {
        try await geminiStreaming.testConnection(apiKey: apiKey, model: preferences.geminiModelName)
    }

    func summarizeSession(_ session: TranscriptSession) async throws -> String {
        let apiKey = KeychainManager.shared.loadGeminiAPIKey()
        return try await geminiStreaming.summarizeTranscript(
            title: session.title,
            entries: session.sortedEntries,
            targetLanguage: preferences.targetLanguage,
            model: preferences.geminiModelName,
            apiKey: apiKey
        )
    }

    func lookupVocabulary(term: String, contextSentence: String, sourceLanguage: String) async throws -> VocabularyLookupResult {
        let apiKey = KeychainManager.shared.loadGeminiAPIKey()
        if !apiKey.isEmpty && isOnline {
            return try await geminiStreaming.lookupVocabulary(
                term: term,
                contextSentence: contextSentence,
                sourceLanguage: sourceLanguage,
                targetLanguage: preferences.targetLanguage,
                model: preferences.geminiModelName,
                apiKey: apiKey
            )
        } else {
            let translated = try await offlineBridge.translate(
                term,
                sourceCode: sourceLanguage.lowercased(),
                targetCode: preferences.targetLanguageCode
            )
            let exampleTR = (try? await offlineBridge.translate(
                contextSentence,
                sourceCode: sourceLanguage.lowercased(),
                targetCode: preferences.targetLanguageCode
            )) ?? contextSentence
            return VocabularyLookupResult(
                word: term,
                meaningTR: translated,
                exampleOriginal: contextSentence,
                exampleTR: exampleTR,
                sourceLanguage: sourceLanguage
            )
        }
    }

    // MARK: - Private Routing

    private func startNetworkMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = self.isOnline != online
                self.isOnline = online
                if changed && self.isRunning {
                    await self.reconfigureEngineIfNeeded()
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    private func wireCallbacks() {
        geminiLive.onSubtitle = { [weak self] result, isPartial in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.emit(result: result, timestamp: Date().timeIntervalSince(self.sessionStartTime), isPartial: isPartial)
            }
        }

        geminiLive.onError = { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.statusBannerMessage = error.localizedDescription
                if self.preferences.autoFallbackToOffline {
                    await self.switchToOfflineFallback(reason: "Gemini Live kesildi — Çevrimdışı moda geçildi.")
                }
            }
        }

        speechRecognizer.onTranscription = { [weak self] spokenText, isFinal in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.effectiveMode == .offlineApple else { return }
                let start = Date()
                do {
                    let translated = try await self.offlineBridge.translate(
                        spokenText,
                        sourceCode: self.preferences.sourceLanguageCode,
                        targetCode: self.preferences.targetLanguageCode
                    )
                    let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
                    let result = TranslationResult(
                        originalText: spokenText,
                        translatedText: translated,
                        detectedLanguageCode: self.preferences.sourceLanguage.shortTag,
                        latencyMs: latency
                    )
                    self.emit(
                        result: result,
                        timestamp: Date().timeIntervalSince(self.sessionStartTime),
                        isPartial: !isFinal
                    )
                } catch {
                    self.statusBannerMessage = error.localizedDescription
                }
            }
        }

        speechRecognizer.onError = { [weak self] error in
            Task { @MainActor [weak self] in
                self?.statusBannerMessage = error.localizedDescription
            }
        }
    }

    private func resolveEffectiveMode() -> TranslationEngineMode {
        let requested = preferences.engineMode
        if requested == .offlineApple {
            return .offlineApple
        }
        let hasKey = KeychainManager.shared.hasGeminiAPIKey
        if (!isOnline || !hasKey) && preferences.autoFallbackToOffline {
            return .offlineApple
        }
        return requested
    }

    private func reconfigureEngineIfNeeded() async {
        let nextMode = resolveEffectiveMode()
        if nextMode != effectiveMode {
            await activateResolvedEngine()
        }
    }

    private func activateResolvedEngine() async {
        geminiLive.disconnect()
        speechRecognizer.stop()

        let resolved = resolveEffectiveMode()
        effectiveMode = resolved
        isUsingOfflineFallback = (preferences.engineMode != .offlineApple && resolved == .offlineApple)
        activeEngineLabel = isUsingOfflineFallback ? "Çevrimdışı (Yedek)" : resolved.shortBadge

        switch resolved {
        case .geminiLive:
            let apiKey = KeychainManager.shared.loadGeminiAPIKey()
            do {
                try await geminiLive.connect(apiKey: apiKey, preferences: preferences)
                statusBannerMessage = nil
            } catch {
                statusBannerMessage = error.localizedDescription
                if preferences.autoFallbackToOffline {
                    await switchToOfflineFallback(reason: "Gemini Live bağlanamadı — Çevrimdışı moda geçildi.")
                }
            }

        case .geminiFlashStreaming:
            if !KeychainManager.shared.hasGeminiAPIKey {
                statusBannerMessage = "Ayarlar'dan ücretsiz Google Gemini API anahtarı ekleyin veya Çevrimdışı moda geçin."
            } else {
                statusBannerMessage = nil
            }

        case .offlineApple:
            let localeID = preferences.sourceLanguageCode == "auto"
                ? preferences.speechLocaleForOfflineAuto
                : preferences.sourceLanguage.localeIdentifier
            offlineBridge.configurePair(
                sourceCode: preferences.sourceLanguageCode,
                targetCode: preferences.targetLanguageCode
            )
            do {
                try await speechRecognizer.start(localeIdentifier: localeID)
                if isUsingOfflineFallback {
                    statusBannerMessage = isOnline
                        ? "API anahtarı bulunamadı — Çevrimdışı motor etkin."
                        : "İnternet bağlantısı yok — Çevrimdışı motor etkin."
                }
            } catch {
                statusBannerMessage = error.localizedDescription
            }
        }
    }

    private func switchToOfflineFallback(reason: String) async {
        effectiveMode = .offlineApple
        isUsingOfflineFallback = true
        activeEngineLabel = "Çevrimdışı (Yedek)"
        statusBannerMessage = reason
        geminiLive.disconnect()

        let localeID = preferences.sourceLanguageCode == "auto"
            ? preferences.speechLocaleForOfflineAuto
            : preferences.sourceLanguage.localeIdentifier
        try? await speechRecognizer.start(localeIdentifier: localeID)
    }

    private func dispatchFlashAudioChunk(wavData: Data, timestamp: TimeInterval) {
        let apiKey = KeychainManager.shared.loadGeminiAPIKey()
        guard !apiKey.isEmpty else {
            if preferences.autoFallbackToOffline {
                Task { await switchToOfflineFallback(reason: "API anahtarı yok — Çevrimdışı moda geçildi.") }
            }
            return
        }

        let currentPrefs = preferences
        let contextSnapshot = recentTranslatedLines

        activeFlashTask = Task { [weak self] in
            guard let self else { return }
            do {
                if let result = try await self.geminiStreaming.translateAudioChunk(
                    wavData: wavData,
                    preferences: currentPrefs,
                    recentContext: contextSnapshot,
                    apiKey: apiKey
                ) {
                    self.emit(result: result, timestamp: timestamp, isPartial: false)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.statusBannerMessage = error.localizedDescription
                if currentPrefs.autoFallbackToOffline && !self.isOnline {
                    await self.switchToOfflineFallback(reason: "İnternet koptu — Çevrimdışı moda geçildi.")
                }
            }
        }
    }

    private func emit(result: TranslationResult, timestamp: TimeInterval, isPartial: Bool) {
        lastLatencyMs = result.latencyMs
        if !result.detectedLanguageCode.isEmpty {
            detectedLanguageCode = result.detectedLanguageCode
        }
        if !isPartial {
            recordContext(result.translatedText)
        }
        let line = LiveSubtitleLine(
            timestampSeconds: timestamp,
            originalText: result.originalText,
            translatedText: result.translatedText,
            detectedLanguageCode: result.detectedLanguageCode,
            latencyMs: result.latencyMs,
            isPartial: isPartial
        )
        onSubtitleUpdate?(line)
    }

    private func recordContext(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentTranslatedLines.append(trimmed)
        if recentTranslatedLines.count > 6 {
            recentTranslatedLines.removeFirst(recentTranslatedLines.count - 6)
        }
    }
}
