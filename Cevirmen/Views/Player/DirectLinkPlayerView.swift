import SwiftUI

struct DirectLinkPlayerView: View {
    @EnvironmentObject private var appState: AppState

    @StateObject private var webController = EmbeddedWebVideoController()
    @StateObject private var nativeController = NativeStreamPlayerController()

    @State private var urlInput: String = ""
    @State private var activeURL: String?
    @State private var isDirectStreamMode: Bool = false
    @State private var isFullscreen: Bool = false

    @State private var extractedCues: [TimedCaptionCue] = []
    @State private var playerTranscript: [LiveSubtitleLine] = []
    @State private var activeOverlaySubtitle: LiveSubtitleLine?
    @State private var isTranslatingCaptions: Bool = false
    @State private var selectedSpeed: Double = 1.0

    private let playbackSpeeds: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]

    private var activeCurrentTime: TimeInterval {
        isDirectStreamMode ? nativeController.currentTime : webController.currentTime
    }

    private var activeDuration: TimeInterval {
        isDirectStreamMode ? nativeController.duration : webController.duration
    }

    private var activeIsPaused: Bool {
        isDirectStreamMode ? nativeController.isPaused : webController.isPaused
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CinemaTheme.background.ignoresSafeArea()

                if isFullscreen, activeURL != nil {
                    fullscreenPlayerContent
                } else {
                    standardPlayerContent
                }
            }
            .navigationTitle(isFullscreen ? "" : "Linkle İzle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(isFullscreen ? .hidden : .visible, for: .navigationBar)
            .toolbar(isFullscreen ? .hidden : .visible, for: .tabBar)
            .onAppear {
                wireControllers()
                appState.refreshClipboardDetection()
                consumePendingDeepLinkIfAny()
            }
            .onChange(of: appState.pendingDirectLinkURL) { _, _ in
                consumePendingDeepLinkIfAny()
            }
            .onChange(of: webController.currentTime) { _, newTime in
                syncExtractedCue(at: newTime)
            }
            .onDisappear {
                nativeController.stop()
                appState.onDirectLinkAudioSubtitle = nil
                appState.finishDirectLinkSession()
            }
        }
    }

    // MARK: - Standard Portrait Layout

    private var standardPlayerContent: some View {
        VStack(spacing: 12) {
            // URL Bar & Smart Clipboard Chip
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .foregroundStyle(CinemaTheme.teal)
                        TextField("YouTube, web video veya .m3u8 / .mp4 linki...", text: $urlInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .foregroundStyle(CinemaTheme.textPrimary)
                            .onSubmit { openURL(urlInput) }

                        if !urlInput.isEmpty {
                            Button {
                                urlInput = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(CinemaTheme.textMuted)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .cinemaCard(cornerRadius: 12)

                    Button {
                        openURL(urlInput)
                    } label: {
                        Text("Aç")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .background(CinemaTheme.teal, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(CinemaTheme.background)
                    }
                }

                if let clipURL = appState.clipboardDetectedURL, clipURL != activeURL {
                    Button {
                        urlInput = clipURL
                        openURL(clipURL)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.clipboard.fill")
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.amber)
                            Text("Panodaki Linki Aç")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.amber)
                            Text(clipURL)
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textSecondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .cinemaCard(cornerRadius: 10, strokeColor: CinemaTheme.amber.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)

            // Video Player Frame + Native SwiftUI Subtitle Overlay
            if activeURL != nil {
                videoCanvasWithOverlay
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(CinemaTheme.border, lineWidth: 1)
                    )
                    .padding(.horizontal, 14)

                // CORS Audio Blocking 1-Tap Broadcast Fallback Banner
                if !isDirectStreamMode && webController.corsBlockedDetected {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(CinemaTheme.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bu site ses akışını CORS ile koruyor")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.textPrimary)
                            Text("Yayın Moduna geçerek tüm sesleri anında çevirebilirsiniz.")
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textSecondary)
                        }
                        Spacer()
                        Button("Yayın Modu") {
                            appState.selectedTab = .live
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CinemaTheme.amber, in: Capsule())
                        .foregroundStyle(CinemaTheme.background)
                    }
                    .padding(11)
                    .cinemaCard(cornerRadius: 12, strokeColor: CinemaTheme.amber.opacity(0.45))
                    .padding(.horizontal, 14)
                }

                // Interactive Video Controls Bar
                playerControlsBar
                    .padding(.horizontal, 14)

                // Live Scrolling Transcript Drawer (Tap any line to seek!)
                transcriptDrawer
            } else {
                emptyLinkPrompt
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Fullscreen Landscape/Portrait Overlay

    private var fullscreenPlayerContent: some View {
        ZStack(alignment: .topTrailing) {
            videoCanvasWithOverlay
                .ignoresSafeArea()

            VStack {
                HStack(spacing: 10) {
                    Button {
                        appState.subtitleStyle.showDualSubtitles.toggle()
                    } label: {
                        Label(
                            appState.subtitleStyle.showDualSubtitles ? "Çift Altyazı" : "Tek Altyazı",
                            systemImage: "captions.bubble.fill"
                        )
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.65), in: Capsule())
                        .foregroundStyle(CinemaTheme.teal)
                    }

                    Button {
                        skip(by: -10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .padding(8)
                            .background(Color.black.opacity(0.65), in: Circle())
                            .foregroundStyle(.white)
                    }

                    Button {
                        togglePlayPause()
                    } label: {
                        Image(systemName: activeIsPaused ? "play.fill" : "pause.fill")
                            .padding(8)
                            .background(Color.black.opacity(0.65), in: Circle())
                            .foregroundStyle(.white)
                    }

                    Button {
                        skip(by: 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .padding(8)
                            .background(Color.black.opacity(0.65), in: Circle())
                            .foregroundStyle(.white)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreen = false
                        }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.subheadline.weight(.bold))
                            .padding(9)
                            .background(Color.black.opacity(0.7), in: Circle())
                            .foregroundStyle(CinemaTheme.amber)
                    }
                }
                .padding(.top, 14)
                .padding(.trailing, 18)

                Spacer()
            }
        }
    }

    // MARK: - Shared Video + Pinned Subtitle Overlay

    private var videoCanvasWithOverlay: some View {
        ZStack(alignment: .bottom) {
            if isDirectStreamMode {
                NativeAVPlayerLayerView(player: nativeController.player)
            } else {
                EmbeddedWebVideoView(controller: webController, initialURL: activeURL)
            }

            if isTranslatingCaptions {
                VStack {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.75)
                            .tint(CinemaTheme.teal)
                        Text("Altyazılar çevriliyor...")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .padding(.top, 8)
                    Spacer()
                }
            }

            if let activeOverlaySubtitle {
                SubtitleOverlayView(
                    translatedText: activeOverlaySubtitle.translatedText,
                    originalText: activeOverlaySubtitle.originalText,
                    style: appState.subtitleStyle,
                    onWordTap: { word, sentence in
                        appState.openVocabularyLookup(
                            term: word,
                            sentence: sentence,
                            sourceLanguage: activeOverlaySubtitle.detectedLanguageCode
                        )
                    }
                )
                .padding(.horizontal, isFullscreen ? 36 : 12)
                .padding(.bottom, isFullscreen ? 26 : 10)
            }
        }
        .background(Color.black)
    }

    // MARK: - Interactive Controls Bar

    private var playerControlsBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { skip(by: -10) } label: {
                    Image(systemName: "gobackward.10")
                        .font(.title3)
                        .foregroundStyle(CinemaTheme.textPrimary)
                }

                Button { togglePlayPause() } label: {
                    Image(systemName: activeIsPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.title)
                        .foregroundStyle(CinemaTheme.teal)
                }

                Button { skip(by: 10) } label: {
                    Image(systemName: "goforward.10")
                        .font(.title3)
                        .foregroundStyle(CinemaTheme.textPrimary)
                }

                Text(TranscriptExporter.formatDisplayTime(activeCurrentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(CinemaTheme.textSecondary)

                Spacer()

                // Playback Speed Picker
                Menu {
                    ForEach(playbackSpeeds, id: \.self) { speed in
                        Button {
                            selectedSpeed = speed
                            setPlaybackRate(speed)
                        } label: {
                            HStack {
                                Text(speedLabel(speed))
                                if selectedSpeed == speed {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(speedLabel(selectedSpeed))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(CinemaTheme.surfaceElevated, in: Capsule())
                        .foregroundStyle(CinemaTheme.amber)
                }

                // Dual Subtitle Toggle on Player
                Button {
                    appState.subtitleStyle.showDualSubtitles.toggle()
                } label: {
                    Image(systemName: appState.subtitleStyle.showDualSubtitles ? "captions.bubble.fill" : "captions.bubble")
                        .font(.subheadline)
                        .padding(7)
                        .background(
                            appState.subtitleStyle.showDualSubtitles ? CinemaTheme.teal.opacity(0.22) : CinemaTheme.surfaceElevated,
                            in: Circle()
                        )
                        .foregroundStyle(appState.subtitleStyle.showDualSubtitles ? CinemaTheme.teal : CinemaTheme.textSecondary)
                }

                // Fullscreen Toggle
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isFullscreen.toggle()
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline)
                        .padding(7)
                        .background(CinemaTheme.surfaceElevated, in: Circle())
                        .foregroundStyle(CinemaTheme.textPrimary)
                }
            }

            HStack {
                Circle()
                    .fill(CinemaTheme.teal)
                    .frame(width: 6, height: 6)
                Text(isDirectStreamMode ? nativeController.statusText : webController.captionSourceStatus)
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.textSecondary)
                    .lineLimit(1)
                Spacer()
                Text(appState.translationCoordinator.activeEngineLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CinemaTheme.teal)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cinemaCard(cornerRadius: 14)
    }

    // MARK: - Live Scrolling Seeking Transcript Drawer

    private var transcriptDrawer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Etkileşimli Transkript", systemImage: "list.bullet.rectangle.portrait")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CinemaTheme.textSecondary)
                Spacer()
                Text("Satıra dokun → o saniyeye git")
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.textMuted)
            }
            .padding(.horizontal, 16)

            if playerTranscript.isEmpty {
                VStack(spacing: 6) {
                    Text("Video oynatıldıkça çevrilen satırlar burada zaman damgalı olarak listelenecek.")
                        .font(.caption)
                        .foregroundStyle(CinemaTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(playerTranscript) { line in
                                let isCurrent = activeOverlaySubtitle?.id == line.id
                                HStack(alignment: .top, spacing: 10) {
                                    Button {
                                        seek(to: line.timestampSeconds)
                                    } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            Text(TranscriptExporter.formatDisplayTime(line.timestampSeconds))
                                                .font(.caption2.monospacedDigit().weight(.bold))
                                                .foregroundStyle(isCurrent ? CinemaTheme.background : CinemaTheme.teal)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(
                                                    isCurrent ? CinemaTheme.teal : CinemaTheme.teal.opacity(0.14),
                                                    in: Capsule()
                                                )

                                            VStack(alignment: .leading, spacing: 3) {
                                                if appState.subtitleStyle.showDualSubtitles && !line.originalText.isEmpty {
                                                    Text(line.originalText)
                                                        .font(.caption2)
                                                        .foregroundStyle(CinemaTheme.textSecondary)
                                                }
                                                Text(line.translatedText)
                                                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                                    .foregroundStyle(CinemaTheme.textPrimary)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        let sentence = line.originalText.isEmpty ? line.translatedText : line.originalText
                                        let term = sentence.split(separator: " ").map(String.init).first(where: { $0.count >= 4 }) ?? sentence
                                        appState.openVocabularyLookup(
                                            term: term,
                                            sentence: sentence,
                                            sourceLanguage: line.detectedLanguageCode
                                        )
                                    } label: {
                                        Image(systemName: "bookmark.badge.plus")
                                            .font(.subheadline)
                                            .foregroundStyle(CinemaTheme.amber)
                                            .padding(4)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .id(line.id)
                                .padding(10)
                                .background(
                                    isCurrent ? CinemaTheme.surfaceElevated : CinemaTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isCurrent ? CinemaTheme.teal.opacity(0.45) : CinemaTheme.border, lineWidth: 1)
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                    }
                    .onChange(of: activeOverlaySubtitle?.id) { _, newID in
                        if let newID {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(newID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyLinkPrompt: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(CinemaTheme.teal.opacity(0.14))
                        .frame(width: 78, height: 78)
                    Image(systemName: "play.rectangle.on.rectangle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(CinemaTheme.teal)
                }
                .padding(.top, 28)

                VStack(spacing: 6) {
                    Text("Ekran Yayını Olmadan İzle")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(CinemaTheme.textPrimary)
                    Text("Herhangi bir YouTube linkini, web video sayfasını veya doğrudan .m3u8 / .mp4 akışını yapıştırın; gömülü canlı Türkçe altyazılarla izleyin.")
                        .font(.subheadline)
                        .foregroundStyle(CinemaTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)

                VStack(alignment: .leading, spacing: 10) {
                    featureBullet(icon: "bolt.horizontal.fill", color: CinemaTheme.teal, text: "YouTube altyazı izlerini otomatik çekip sıfır gecikmeyle çevirir")
                    featureBullet(icon: "waveform", color: CinemaTheme.amber, text: "Altyazı olmayan videolarda Web Audio / AVPlayer sesini canlı çevirir")
                    featureBullet(icon: "arrow.up.forward.app.fill", color: CinemaTheme.teal, text: "cevirmen://open?url=... kısayolu ile Safari & YouTube'dan tek dokunuşla açılır")
                }
                .padding(16)
                .cinemaCard()
                .padding(.horizontal, 16)
            }
        }
    }

    private func featureBullet(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 22)
            Text(text)
                .font(.caption)
                .foregroundStyle(CinemaTheme.textPrimary)
            Spacer()
        }
    }

    // MARK: - Playback & Translation Wiring

    private func consumePendingDeepLinkIfAny() {
        if let pending = appState.pendingDirectLinkURL, !pending.isEmpty {
            appState.pendingDirectLinkURL = nil
            urlInput = pending
            openURL(pending)
        }
    }

    private func openURL(_ raw: String) {
        var normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        if !normalized.lowercased().hasPrefix("http://") && !normalized.lowercased().hasPrefix("https://") {
            normalized = "https://" + normalized
        }
        guard AppState.isSupportedVideoOrWebURL(normalized) else {
            appState.alertErrorMessage = "Geçerli bir video bağlantısı girin (https://...)."
            return
        }

        nativeController.stop()
        extractedCues.removeAll()
        playerTranscript.removeAll()
        activeOverlaySubtitle = nil
        activeURL = normalized
        isDirectStreamMode = AppState.isDirectStreamURL(normalized)

        appState.startDirectLinkSession(
            urlString: normalized,
            title: AppState.cleanHostTitle(from: normalized)
        )

        Task {
            await appState.translationCoordinator.startSession(preferences: appState.preferences)
        }

        if isDirectStreamMode {
            nativeController.load(urlString: normalized)
        } else {
            webController.load(urlString: normalized)
        }
    }

    private func wireControllers() {
        webController.onExtractedCaptions = { cues in
            Task { @MainActor in
                await handleExtractedCaptions(cues)
            }
        }

        webController.onLiveTextCue = { text, time in
            Task { @MainActor in
                if let translated = await appState.translationCoordinator.translateCaptionText(text, timestamp: time) {
                    activeOverlaySubtitle = translated
                    appendTranscriptLine(translated)
                }
            }
        }

        webController.onWebAudioPCM16 = { pcmData, rms, time in
            Task { @MainActor in
                appState.pushWaveformLevel(rms)
                appState.translationCoordinator.ingestPCM16(pcmData, timestampOverride: time)
            }
        }

        nativeController.onPCM16Audio = { pcmData, rms, time in
            Task { @MainActor in
                appState.pushWaveformLevel(rms)
                appState.translationCoordinator.ingestPCM16(pcmData, timestampOverride: time)
            }
        }

        // Receive live audio subtitles when Direct Link audio capture (Web Audio / AVPlayer) is active
        appState.onDirectLinkAudioSubtitle = { line in
            if activeURL != nil && extractedCues.isEmpty {
                activeOverlaySubtitle = line
                if !line.isPartial {
                    appendTranscriptLine(line)
                }
            }
        }
    }

    private func handleExtractedCaptions(_ cues: [TimedCaptionCue]) async {
        extractedCues = cues
        isTranslatingCaptions = true

        // Translate in responsive batches of 18 cues so early subtitles appear almost immediately
        let batchSize = 18
        var startIndex = 0
        while startIndex < extractedCues.count {
            let endIndex = min(startIndex + batchSize, extractedCues.count)
            let slice = Array(extractedCues[startIndex..<endIndex])
            let translations = await appState.translationCoordinator.translateCaptionBatch(slice)

            for idx in startIndex..<endIndex {
                let cue = extractedCues[idx]
                if let tr = translations[cue.id] {
                    extractedCues[idx].translatedText = tr
                    let line = LiveSubtitleLine(
                        id: cue.id,
                        timestampSeconds: cue.startTime,
                        originalText: cue.originalText,
                        translatedText: tr,
                        detectedLanguageCode: appState.preferences.sourceLanguage.shortTag,
                        latencyMs: appState.translationCoordinator.lastLatencyMs,
                        isPartial: false
                    )
                    appendTranscriptLine(line)
                }
            }

            if startIndex == 0 {
                isTranslatingCaptions = false
                syncExtractedCue(at: webController.currentTime)
            }
            startIndex = endIndex
        }
        isTranslatingCaptions = false
    }

    private func syncExtractedCue(at time: TimeInterval) {
        guard !extractedCues.isEmpty else { return }
        if let matched = extractedCues.first(where: { time >= $0.startTime && time <= $0.endTime + 0.35 }) {
            let translated = matched.translatedText ?? matched.originalText
            if activeOverlaySubtitle?.id != matched.id {
                activeOverlaySubtitle = LiveSubtitleLine(
                    id: matched.id,
                    timestampSeconds: matched.startTime,
                    originalText: matched.originalText,
                    translatedText: translated,
                    detectedLanguageCode: appState.preferences.sourceLanguage.shortTag,
                    latencyMs: appState.translationCoordinator.lastLatencyMs
                )
            }
        }
    }

    private func appendTranscriptLine(_ line: LiveSubtitleLine) {
        if !playerTranscript.contains(where: { $0.id == line.id }) {
            playerTranscript.append(line)
            playerTranscript.sort { $0.timestampSeconds < $1.timestampSeconds }
            appState.recordDirectLinkSubtitle(line)
        }
    }

    private func seek(to seconds: TimeInterval) {
        if isDirectStreamMode {
            nativeController.seek(to: seconds)
        } else {
            webController.seek(to: seconds)
        }
    }

    private func skip(by delta: TimeInterval) {
        if isDirectStreamMode {
            nativeController.skip(by: delta)
        } else {
            webController.skip(by: delta)
        }
    }

    private func setPlaybackRate(_ rate: Double) {
        if isDirectStreamMode {
            nativeController.setPlaybackRate(rate)
        } else {
            webController.setPlaybackRate(rate)
        }
    }

    private func togglePlayPause() {
        if isDirectStreamMode {
            nativeController.togglePlayPause()
        } else {
            webController.togglePlayPause()
        }
    }

    private func speedLabel(_ speed: Double) -> String {
        if speed == floor(speed) {
            return "\(Int(speed))x"
        }
        return String(format: "%.2gx", speed)
    }
}
