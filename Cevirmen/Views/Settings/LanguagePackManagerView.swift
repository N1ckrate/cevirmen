import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// In-app Offline Language Pack Manager ("Dil Paketleri Yönetimi") powered by Apple's
/// `Translation` framework (`LanguageAvailability` + `TranslationSession.prepareTranslation()`).
struct LanguagePackManagerView: View {
    @EnvironmentObject private var appState: AppState

    @State private var statuses: [String: OfflineLanguagePackStatus] = [:]
    @State private var isRefreshing = false
    @State private var statusBanner: String?
    @State private var downloadConfigBox: Any?

    private var targetLanguage: LanguageOption {
        appState.preferences.targetLanguage
    }

    private var downloadableLanguages: [LanguageOption] {
        LanguageOption.allLanguages.filter { $0.code != targetLanguage.code }
    }

    var body: some View {
        ZStack {
            CinemaTheme.cinemaBackdrop.ignoresSafeArea()

            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(CinemaTheme.teal)
                            Text("Çevrimdışı Apple Dil Paketleri")
                                .font(.headline)
                                .foregroundStyle(CinemaTheme.textPrimary)
                        }
                        Text("Dil paketlerini iPhone'unuza indirdikten sonra internet bağlantısı ve API anahtarı olmadan tamamen ücretsiz canlı çeviri yapabilirsiniz. Hedef dil: \(targetLanguage.nameTR).")
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.textSecondary)

                        if let statusBanner {
                            Text(statusBanner)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CinemaTheme.amber)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(CinemaTheme.surface)
                }

                Section("Dil Çiftleri (Kaynak → \(targetLanguage.nameTR))") {
                    ForEach(downloadableLanguages) { language in
                        let status = statuses[language.code] ?? .checking
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(language.nameTR) (\(language.nativeName))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Text(status.displayLabelTR)
                                    .font(.caption2)
                                    .foregroundStyle(statusColor(status))
                            }

                            Spacer()

                            actionControl(for: language, status: status)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(CinemaTheme.surface)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Dil Paketleri Yönetimi")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refreshAllStatuses() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(CinemaTheme.teal)
                }
                .disabled(isRefreshing)
            }
        }
        .modifier(DownloadTriggerModifier(configBox: $downloadConfigBox) { message in
            statusBanner = message
            Task { await refreshAllStatuses() }
        })
        .task {
            await refreshAllStatuses()
        }
    }

    @ViewBuilder
    private func actionControl(for language: LanguageOption, status: OfflineLanguagePackStatus) -> some View {
        switch status {
        case .installed:
            Label("Hazır", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(CinemaTheme.teal)

        case .downloadable:
            Button {
                triggerDownload(from: language, to: targetLanguage)
            } label: {
                Text("İndir")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(CinemaTheme.teal, in: Capsule())
                    .foregroundStyle(CinemaTheme.background)
            }
            .buttonStyle(.plain)

        case .checking:
            ProgressView()
                .scaleEffect(0.8)
                .tint(CinemaTheme.teal)

        case .unsupported:
            Text("Yok")
                .font(.caption2)
                .foregroundStyle(CinemaTheme.textMuted)

        case .requiresIOS18:
            Text("iOS 18+")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(CinemaTheme.amber)
        }
    }

    private func statusColor(_ status: OfflineLanguagePackStatus) -> Color {
        switch status {
        case .installed: return CinemaTheme.teal
        case .downloadable: return CinemaTheme.amber
        case .checking: return CinemaTheme.textSecondary
        case .unsupported, .requiresIOS18: return CinemaTheme.textMuted
        }
    }

    private func refreshAllStatuses() async {
        isRefreshing = true
        for lang in downloadableLanguages {
            let status = await appState.offlineBridge.checkAvailability(from: lang, to: targetLanguage)
            statuses[lang.code] = status
        }
        isRefreshing = false
    }

    private func triggerDownload(from source: LanguageOption, to target: LanguageOption) {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            statusBanner = "\(source.nameTR) → \(target.nameTR) paketi için iOS indirme penceresi açılıyor..."
            downloadConfigBox = TranslationSession.Configuration(
                source: source.localeLanguage,
                target: target.localeLanguage
            )
        } else {
            statusBanner = "Çevrimdışı dil paketi indirme özelliği iOS 18.0 veya üzeri gerektirir."
        }
        #else
        statusBanner = "Bu iOS sürümünde Apple Translation çerçevesi bulunmuyor."
        #endif
    }
}

private struct DownloadTriggerModifier: ViewModifier {
    @Binding var configBox: Any?
    var onFinished: (String) -> Void

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let typedConfig = configBox as? TranslationSession.Configuration
            content.translationTask(typedConfig) { session in
                do {
                    try await session.prepareTranslation()
                    await MainActor.run {
                        configBox = nil
                        onFinished("Dil paketi başarıyla indirildi ve çevrimdışı kullanıma hazır!")
                    }
                } catch {
                    await MainActor.run {
                        configBox = nil
                        onFinished("İndirme tamamlanamadı: \(error.localizedDescription)")
                    }
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
