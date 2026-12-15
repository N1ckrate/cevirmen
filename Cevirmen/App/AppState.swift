import Combine
import Foundation
import SwiftData
import SwiftUI
import UIKit

enum AppTab: Int, Hashable {
    case live = 0
    case directLink = 1
    case archive = 2
    case settings = 3
}

struct VocabularyLookupRequest: Identifiable {
    let id = UUID()
    let term: String
    let contextSentence: String
    let sourceLanguage: String
}

/// Central application coordinator wiring ReplayKit IPC, Ambient Mic, Direct Link Player,
/// Hybrid Translation (Gemini / Offline), PiP Renderer, Live Activity, and SwiftData logging.
@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .live
    @Published var preferences: TranslationPreferences {
        didSet {
            preferences.save()
            translationCoordinator.updatePreferences(preferences)
        }
    }
    @Published var subtitleStyle: SubtitleStyleConfig {
        didSet {
            subtitleStyle.save()
            pipController.updateStyle(subtitleStyle)
        }
    }

    @Published var captureSourceMode: AudioCaptureSourceMode = .systemBroadcast
    @Published private(set) var isBroadcastActive: Bool = false
    @Published private(set) var isMicrophoneActive: Bool = false
    @Published var currentSubtitle: LiveSubtitleLine?
    @Published var liveTranscriptLines: [LiveSubtitleLine] = []
    @Published var audioLevel: Float = 0
    @Published var waveformBars: [Float] = Array(repeating: 0.08, count: 18)
    @Published var alertErrorMessage: String?

    // Direct Link & Smart Clipboard
    @Published var pendingDirectLinkURL: String?
    @Published var clipboardDetectedURL: String?

    // Tap-to-Save Vocabulary Sheet
    @Published var activeVocabularyLookup: VocabularyLookupRequest?

    /// Optional hook used by Direct Link Player when translating raw Web Audio / AVPlayer PCM.
    var onDirectLinkAudioSubtitle: ((LiveSubtitleLine) -> Void)?

    let offlineBridge: AppleOfflineTranslationBridge
    let translationCoordinator: HybridTranslationCoordinator
    let pipController: PiPSubtitleController
    let liveActivityManager: LiveActivityManager

    private let broadcastReceiver = BroadcastAudioReceiver()
    private let microphoneCapturer = AmbientMicrophoneCapturer()

    private var modelContext: ModelContext?
    private var activeSwiftDataSession: TranscriptSession?
    nonisolated(unsafe) private var stopAllToken: UUID?
    private var cancellables = Set<AnyCancellable>()

    var isLiveTranslationRunning: Bool {
        isBroadcastActive || isMicrophoneActive
    }

    init() {
        let loadedPrefs = TranslationPreferences.load()
        let loadedStyle = SubtitleStyleConfig.load()
        let bridge = AppleOfflineTranslationBridge()
        let coordinator = HybridTranslationCoordinator(offlineBridge: bridge)
        let pip = PiPSubtitleController()
        let liveActivity = LiveActivityManager()

        self.preferences = loadedPrefs
        self.subtitleStyle = loadedStyle
        self.offlineBridge = bridge
        self.translationCoordinator = coordinator
        self.pipController = pip
        self.liveActivityManager = liveActivity

        pip.updateStyle(loadedStyle)
        coordinator.updatePreferences(loadedPrefs)

        wirePipelines()
        observeExternalStopSignal()
        broadcastReceiver.startMonitoring()

        // Relay nested ObservableObject changes so HUD badges re-render smoothly
        coordinator.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        pip.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    deinit {
        if let token = stopAllToken {
            DarwinNotificationCenter.shared.removeObserver(
                name: AppGroupConfig.Notifications.stopAllTranslation,
                token: token
            )
        }
    }

    func attachModelContext(_ context: ModelContext) {
        self.modelContext = context
    }

    // MARK: - Live Broadcast & Ambient Microphone Controls

    func toggleAmbientMicrophone() async {
        if isMicrophoneActive {
            stopAmbientMicrophone()
            return
        }

        if isBroadcastActive {
            stopBroadcastTranslation()
        }

        do {
            captureSourceMode = .ambientMicrophone
            startNewSessionRecord(
                title: "Ortam Mikrofonu • \(Self.shortTimeString())",
                sourceType: "microphone",
                sourceURL: nil
            )
            await translationCoordinator.startSession(preferences: preferences)
            try await microphoneCapturer.start()
            isMicrophoneActive = true
            pipController.startHeartbeat()

            if preferences.enableLiveActivity {
                liveActivityManager.start(
                    sessionTitle: "Ortam Mikrofonu",
                    modeLabel: "Ses İzolasyonlu Mikrofon",
                    targetLanguageCode: preferences.targetLanguage.shortTag,
                    engineLabel: translationCoordinator.activeEngineLabel
                )
            }
        } catch {
            alertErrorMessage = error.localizedDescription
            stopAmbientMicrophone()
        }
    }

    func stopAmbientMicrophone() {
        microphoneCapturer.stop()
        isMicrophoneActive = false
        if !isBroadcastActive {
            finishLiveTranslationInfrastructure()
        }
    }

    func stopBroadcastTranslation() {
        broadcastReceiver.requestStopBroadcast()
        handleBroadcastStopped()
    }

    func stopAllLiveTranslation() {
        if isMicrophoneActive {
            microphoneCapturer.stop()
            isMicrophoneActive = false
        }
        if isBroadcastActive {
            broadcastReceiver.requestStopBroadcast()
            isBroadcastActive = false
        }
        finishLiveTranslationInfrastructure()
    }

    // MARK: - Direct Link Session Recording & Deep Links

    func startDirectLinkSession(urlString: String, title: String) {
        finishActiveSwiftDataSession()
        startNewSessionRecord(
            title: title.isEmpty ? Self.cleanHostTitle(from: urlString) : title,
            sourceType: "direct_link",
            sourceURL: urlString
        )
    }

    func recordDirectLinkSubtitle(_ line: LiveSubtitleLine) {
        persistSubtitleEntry(line)
    }

    func finishDirectLinkSession() {
        finishActiveSwiftDataSession()
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == AppGroupConfig.urlScheme else {
            if url.scheme == "http" || url.scheme == "https" {
                pendingDirectLinkURL = url.absoluteString
                selectedTab = .directLink
            }
            return
        }

        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let target = components.queryItems?.first(where: { $0.name == "url" })?.value,
           !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pendingDirectLinkURL = target
            selectedTab = .directLink
        }
    }

    func refreshClipboardDetection() {
        guard UIPasteboard.general.hasStrings || UIPasteboard.general.hasURLs else {
            clipboardDetectedURL = nil
            return
        }

        if let url = UIPasteboard.general.url, Self.isSupportedVideoOrWebURL(url.absoluteString) {
            clipboardDetectedURL = url.absoluteString
            return
        }

        if let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           Self.isSupportedVideoOrWebURL(str) {
            clipboardDetectedURL = str
        } else {
            clipboardDetectedURL = nil
        }
    }

    func openClipboardLink() {
        guard let url = clipboardDetectedURL else { return }
        pendingDirectLinkURL = url
        selectedTab = .directLink
    }

    func openVocabularyLookup(term: String, sentence: String, sourceLanguage: String) {
        let cleaned = term.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        guard !cleaned.isEmpty else { return }
        activeVocabularyLookup = VocabularyLookupRequest(
            term: cleaned,
            contextSentence: sentence,
            sourceLanguage: sourceLanguage.isEmpty ? "EN" : sourceLanguage
        )
    }

    func pushExternalSubtitle(_ line: LiveSubtitleLine, updatePiP: Bool = false, record: Bool = true) {
        currentSubtitle = line
        if !line.isPartial {
            liveTranscriptLines.append(line)
            if liveTranscriptLines.count > 200 {
                liveTranscriptLines.removeFirst(liveTranscriptLines.count - 200)
            }
            if record {
                persistSubtitleEntry(line)
            }
        }
        if updatePiP {
            pipController.updateSubtitle(
                translated: line.translatedText,
                original: line.originalText,
                detectedLanguage: line.detectedLanguageCode,
                targetLanguage: preferences.targetLanguage.shortTag,
                engineBadge: translationCoordinator.activeEngineLabel
            )
        }
    }

    // MARK: - Private Pipeline Wiring

    private func wirePipelines() {
        broadcastReceiver.onBroadcastStarted = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.handleBroadcastStarted()
            }
        }

        broadcastReceiver.onBroadcastStopped = { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleBroadcastStopped()
            }
        }

        broadcastReceiver.onPCMData = { [weak self] pcmData, rms in
            Task { @MainActor [weak self] in
                guard let self, self.isBroadcastActive else { return }
                self.pushWaveformLevel(rms)
                self.translationCoordinator.ingestPCM16(pcmData)
            }
        }

        microphoneCapturer.onPCMData = { [weak self] pcmData, rms in
            Task { @MainActor [weak self] in
                guard let self, self.isMicrophoneActive else { return }
                self.pushWaveformLevel(rms)
                self.translationCoordinator.ingestPCM16(pcmData)
            }
        }

        translationCoordinator.onSubtitleUpdate = { [weak self] line in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentSubtitle = line

                if self.selectedTab == .directLink, let directHook = self.onDirectLinkAudioSubtitle {
                    directHook(line)
                    return
                }

                if !line.isPartial {
                    self.liveTranscriptLines.append(line)
                    if self.liveTranscriptLines.count > 250 {
                        self.liveTranscriptLines.removeFirst(self.liveTranscriptLines.count - 250)
                    }
                    self.persistSubtitleEntry(line)
                }

                self.pipController.updateSubtitle(
                    translated: line.translatedText,
                    original: line.originalText,
                    detectedLanguage: line.detectedLanguageCode,
                    targetLanguage: self.preferences.targetLanguage.shortTag,
                    engineBadge: self.translationCoordinator.activeEngineLabel
                )

                if self.preferences.enableLiveActivity && self.isLiveTranslationRunning {
                    self.liveActivityManager.update(
                        translatedText: line.translatedText,
                        originalText: line.originalText,
                        showDualSubtitle: self.subtitleStyle.showDualSubtitles,
                        detectedLanguageCode: line.detectedLanguageCode,
                        targetLanguageCode: self.preferences.targetLanguage.shortTag,
                        engineLabel: self.translationCoordinator.activeEngineLabel,
                        latencyMs: line.latencyMs
                    )
                }
            }
        }
    }

    private func handleBroadcastStarted() async {
        guard !isBroadcastActive else { return }
        if isMicrophoneActive {
            microphoneCapturer.stop()
            isMicrophoneActive = false
        }

        captureSourceMode = .systemBroadcast
        isBroadcastActive = true
        liveTranscriptLines.removeAll()

        AudioSessionManager.shared.startBackgroundKeepAlive()
        startNewSessionRecord(
            title: "Canlı Yayın • \(Self.shortTimeString())",
            sourceType: "broadcast",
            sourceURL: nil
        )
        await translationCoordinator.startSession(preferences: preferences)

        pipController.updateSubtitle(
            translated: "Sistem sesi yakalanıyor — başka uygulamaya geçebilirsiniz",
            original: "",
            detectedLanguage: preferences.sourceLanguage.shortTag,
            targetLanguage: preferences.targetLanguage.shortTag,
            engineBadge: translationCoordinator.activeEngineLabel
        )
        pipController.startHeartbeat()

        if preferences.autoLaunchPiPOnBroadcast {
            pipController.startPictureInPicture()
        }

        if preferences.enableLiveActivity {
            liveActivityManager.start(
                sessionTitle: "Canlı Sistem Sesi",
                modeLabel: "ReplayKit Yayın Çevirisi",
                targetLanguageCode: preferences.targetLanguage.shortTag,
                engineLabel: translationCoordinator.activeEngineLabel
            )
        }
    }

    private func handleBroadcastStopped() {
        isBroadcastActive = false
        if !isMicrophoneActive {
            finishLiveTranslationInfrastructure()
        }
    }

    private func finishLiveTranslationInfrastructure() {
        translationCoordinator.stopSession()
        AudioSessionManager.shared.stopBackgroundKeepAlive()
        pipController.stopPictureInPicture()
        audioLevel = 0
        waveformBars = Array(repeating: 0.08, count: 18)
        finishActiveSwiftDataSession()
        Task {
            await liveActivityManager.endAll()
        }
    }

    private func observeExternalStopSignal() {
        stopAllToken = DarwinNotificationCenter.shared.addObserver(for: AppGroupConfig.Notifications.stopAllTranslation) { [weak self] in
            Task { @MainActor [weak self] in
                self?.stopAllLiveTranslation()
            }
        }
    }

    func pushWaveformLevel(_ rms: Float) {
        let clamped = max(0.06, min(1.0, rms))
        audioLevel = clamped
        waveformBars.removeFirst()
        waveformBars.append(clamped)
    }

    // MARK: - SwiftData Logging

    private func startNewSessionRecord(title: String, sourceType: String, sourceURL: String?) {
        guard let modelContext else { return }
        finishActiveSwiftDataSession()

        let session = TranscriptSession(
            title: title,
            sourceType: sourceType,
            sourceURL: sourceURL,
            contextProfileRaw: preferences.contextProfile.rawValue,
            engineUsed: translationCoordinator.activeEngineLabel,
            startedAt: Date()
        )
        modelContext.insert(session)
        try? modelContext.save()
        activeSwiftDataSession = session
    }

    private func persistSubtitleEntry(_ line: LiveSubtitleLine) {
        guard let modelContext, let session = activeSwiftDataSession else { return }
        let trimmed = line.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let entry = TranscriptEntry(
            timestampSeconds: line.timestampSeconds,
            originalText: line.originalText,
            translatedText: trimmed,
            detectedLanguageCode: line.detectedLanguageCode,
            createdAt: line.createdAt,
            session: session
        )
        session.entries.append(entry)
        modelContext.insert(entry)
        try? modelContext.save()
    }

    private func finishActiveSwiftDataSession() {
        guard let session = activeSwiftDataSession else { return }
        session.endedAt = Date()
        if session.entries.isEmpty, let modelContext {
            modelContext.delete(session)
        }
        try? modelContext?.save()
        activeSwiftDataSession = nil
    }

    // MARK: - URL Utilities

    static func isSupportedVideoOrWebURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    static func isDirectStreamURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard let url = URL(string: raw) else { return false }
        let ext = url.pathExtension.lowercased()
        if ["m3u8", "mp4", "mov", "m4v", "ts"].contains(ext) {
            return true
        }
        return lower.contains(".m3u8") || lower.contains(".mp4?")
    }

    static func cleanHostTitle(from raw: String) -> String {
        guard let host = URL(string: raw)?.host else { return "Video Oturumu" }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private static func shortTimeString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date())
    }
}
