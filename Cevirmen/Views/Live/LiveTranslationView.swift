import SwiftUI

struct LiveTranslationView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showStyleStudio = false

    var body: some View {
        NavigationStack {
            ZStack {
                CinemaTheme.cinemaBackdrop.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // Smart Clipboard Quick Open Chip
                        if let clipURL = appState.clipboardDetectedURL {
                            Button {
                                appState.openClipboardLink()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "link.badge.plus")
                                        .foregroundStyle(CinemaTheme.amber)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Panodaki Linki Aç")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(CinemaTheme.amber)
                                        Text(clipURL)
                                            .font(.caption2)
                                            .foregroundStyle(CinemaTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.right.circle.fill")
                                        .foregroundStyle(CinemaTheme.amber)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .cinemaCard(cornerRadius: 14, strokeColor: CinemaTheme.amber.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                        }

                        // Status / Fallback Warning Banner
                        if let banner = appState.translationCoordinator.statusBannerMessage {
                            HStack(spacing: 10) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(CinemaTheme.amber)
                                Text(banner)
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                            }
                            .padding(12)
                            .cinemaCard(cornerRadius: 12, strokeColor: CinemaTheme.amber.opacity(0.4))
                        }

                        // Live Telemetry HUD (Waveform, Detected Lang, Engine, Latency ms)
                        LiveHUDCard(
                            waveformBars: appState.waveformBars,
                            detectedLanguage: appState.translationCoordinator.detectedLanguageCode,
                            targetLanguage: appState.preferences.targetLanguage.shortTag,
                            engineLabel: appState.translationCoordinator.activeEngineLabel,
                            latencyMs: appState.translationCoordinator.lastLatencyMs,
                            isActive: appState.isLiveTranslationRunning,
                            isOnline: appState.translationCoordinator.isOnline
                        )

                        // Primary Broadcast CTA + Ambient Microphone Toggle
                        VStack(spacing: 10) {
                            BroadcastStartButton(
                                isActive: appState.isBroadcastActive,
                                onStopTap: { appState.stopBroadcastTranslation() }
                            )

                            HStack(spacing: 10) {
                                // Ambient Microphone Fallback Mode Button
                                Button {
                                    Task { await appState.toggleAmbientMicrophone() }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: appState.isMicrophoneActive ? "mic.slash.fill" : "mic.fill")
                                            .foregroundStyle(appState.isMicrophoneActive ? CinemaTheme.coral : CinemaTheme.amber)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(appState.isMicrophoneActive ? "Mikrofonu Durdur" : "Ortam Mikrofonu")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(CinemaTheme.textPrimary)
                                            Text("TV, PC veya yüz yüze (Ses İzolasyonu)")
                                                .font(.caption2)
                                                .foregroundStyle(CinemaTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(12)
                                    .cinemaCard(
                                        cornerRadius: 14,
                                        strokeColor: appState.isMicrophoneActive ? CinemaTheme.coral.opacity(0.55) : CinemaTheme.border
                                    )
                                }
                                .buttonStyle(.plain)

                                // PiP Launch / Toggle Button
                                Button {
                                    if appState.pipController.isPiPActive {
                                        appState.pipController.stopPictureInPicture()
                                    } else {
                                        appState.pipController.startPictureInPicture()
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: appState.pipController.isPiPActive ? "pip.exit" : "pip.enter")
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(appState.pipController.isPiPActive ? CinemaTheme.amber : CinemaTheme.teal)
                                        Text(appState.pipController.isPiPActive ? "PiP Açık" : "PiP Aç")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(CinemaTheme.textPrimary)
                                    }
                                    .frame(width: 82)
                                    .padding(.vertical, 12)
                                    .cinemaCard(
                                        cornerRadius: 14,
                                        strokeColor: appState.pipController.isPiPActive ? CinemaTheme.amber.opacity(0.5) : CinemaTheme.teal.opacity(0.35)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Native PiP Live Subtitle Canvas Host & Preview
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Yüzen Altyazı Çubuğu (PiP)", systemImage: "rectangle.inset.bottomright.filled")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(CinemaTheme.textSecondary)
                                Spacer()
                                Button {
                                    showStyleStudio = true
                                } label: {
                                    Label("Stil Stüdyosu", systemImage: "paintbrush.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(CinemaTheme.teal)
                                }
                            }

                            PiPCanvasPreviewView(displayLayer: appState.pipController.displayLayer)
                                .aspectRatio(960.0 / 270.0, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(CinemaTheme.teal.opacity(0.28), lineWidth: 1)
                                )

                            if let pipErr = appState.pipController.pipErrorMessage {
                                Text(pipErr)
                                    .font(.caption2)
                                    .foregroundStyle(CinemaTheme.coral)
                            }
                        }
                        .padding(14)
                        .cinemaCard()

                        // Quick Controls: Dual Subtitle + Context Translation Profiles
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Çift Altyazı (Orijinal + \(appState.preferences.targetLanguage.shortTag))", systemImage: "text.alignleft")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                                Toggle("", isOn: $appState.subtitleStyle.showDualSubtitles)
                                    .labelsHidden()
                                    .tint(CinemaTheme.teal)
                            }

                            Divider().overlay(CinemaTheme.border)

                            Text("BAĞLAM MODU")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(CinemaTheme.textSecondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(TranslationContextProfile.allCases) { profile in
                                        let isSelected = appState.preferences.contextProfile == profile
                                        Button {
                                            appState.preferences.contextProfile = profile
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: profile.iconName)
                                                    .font(.caption)
                                                Text(profile.displayName)
                                                    .font(.caption.weight(.semibold))
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                isSelected ? CinemaTheme.teal : CinemaTheme.surfaceElevated,
                                                in: Capsule()
                                            )
                                            .foregroundStyle(isSelected ? CinemaTheme.background : CinemaTheme.textPrimary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .cinemaCard()

                        // Live Transcript Feed (Tap any line to inspect/save vocabulary)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Canlı Transkript", systemImage: "text.bubble.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                                if !appState.liveTranscriptLines.isEmpty {
                                    Text("Kelimeye dokunup kaydet")
                                        .font(.caption2)
                                        .foregroundStyle(CinemaTheme.textMuted)
                                }
                            }

                            if appState.liveTranscriptLines.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "captions.bubble")
                                        .font(.title2)
                                        .foregroundStyle(CinemaTheme.textMuted)
                                    Text("Yayın veya mikrofon başladığında canlı Türkçe altyazılar burada akacak.")
                                        .font(.caption)
                                        .foregroundStyle(CinemaTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                            } else {
                                LazyVStack(spacing: 8) {
                                    ForEach(appState.liveTranscriptLines.reversed().prefix(40)) { line in
                                        Button {
                                            let sentence = line.originalText.isEmpty ? line.translatedText : line.originalText
                                            let term = sentence.split(separator: " ").map(String.init).first(where: { $0.count >= 4 }) ?? sentence
                                            appState.openVocabularyLookup(
                                                term: term,
                                                sentence: sentence,
                                                sourceLanguage: line.detectedLanguageCode
                                            )
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack {
                                                    Text(TranscriptExporter.formatDisplayTime(line.timestampSeconds))
                                                        .font(.caption2.monospacedDigit())
                                                        .foregroundStyle(CinemaTheme.teal)
                                                    Text(line.detectedLanguageCode)
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(CinemaTheme.amber)
                                                    Spacer()
                                                    Image(systemName: "bookmark.badge.plus")
                                                        .font(.caption2)
                                                        .foregroundStyle(CinemaTheme.textMuted)
                                                }
                                                if appState.subtitleStyle.showDualSubtitles && !line.originalText.isEmpty {
                                                    Text(line.originalText)
                                                        .font(.caption)
                                                        .foregroundStyle(CinemaTheme.textSecondary)
                                                }
                                                Text(line.translatedText)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(CinemaTheme.textPrimary)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(11)
                                            .background(CinemaTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .cinemaCard()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("Çevirmen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showStyleStudio = true
                    } label: {
                        Image(systemName: "textformat.size")
                            .foregroundStyle(CinemaTheme.teal)
                    }
                }
            }
            .sheet(isPresented: $showStyleStudio) {
                NavigationStack {
                    SubtitleStudioView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Bitti") { showStyleStudio = false }
                                    .foregroundStyle(CinemaTheme.teal)
                            }
                        }
                }
            }
        }
    }
}
