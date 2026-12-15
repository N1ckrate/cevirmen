import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var apiKeyInput: String = ""
    @State private var isAPIKeyVisible: Bool = false
    @State private var isTestingAPI: Bool = false
    @State private var apiTestStatus: String?
    @State private var apiTestSuccess: Bool = false
    @State private var includeMicInBroadcast: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                CinemaTheme.cinemaBackdrop.ignoresSafeArea()

                Form {
                    // 1. Google Gemini Pro Mode (BYOK Keychain Setup + 1-Tap Connection Test)
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Google Gemini API Anahtarı", systemImage: "key.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CinemaTheme.teal)
                                Spacer()
                                if KeychainManager.shared.hasGeminiAPIKey {
                                    Text("Keychain'de Kayıtlı")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(CinemaTheme.teal)
                                }
                            }

                            HStack(spacing: 8) {
                                Group {
                                    if isAPIKeyVisible {
                                        TextField("AIza...", text: $apiKeyInput)
                                    } else {
                                        SecureField("AIza...", text: $apiKeyInput)
                                    }
                                }
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .font(.callout.monospaced())
                                .padding(10)
                                .background(CinemaTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                Button {
                                    isAPIKeyVisible.toggle()
                                } label: {
                                    Image(systemName: isAPIKeyVisible ? "eye.slash" : "eye")
                                        .foregroundStyle(CinemaTheme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    saveAPIKey()
                                } label: {
                                    Text("Kaydet")
                                        .font(.caption.weight(.bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(CinemaTheme.teal, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(CinemaTheme.background)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Task { await testConnection() }
                                } label: {
                                    HStack(spacing: 6) {
                                        if isTestingAPI {
                                            ProgressView()
                                                .scaleEffect(0.75)
                                                .tint(CinemaTheme.amber)
                                        }
                                        Text("Bağlantıyı Test Et")
                                            .font(.caption.weight(.bold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(CinemaTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(CinemaTheme.amber)
                                }
                                .buttonStyle(.plain)
                                .disabled(isTestingAPI)
                            }

                            if let apiTestStatus {
                                HStack(spacing: 6) {
                                    Image(systemName: apiTestSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(apiTestSuccess ? CinemaTheme.teal : CinemaTheme.coral)
                                    Text(apiTestStatus)
                                        .font(.caption)
                                        .foregroundStyle(apiTestSuccess ? CinemaTheme.teal : CinemaTheme.coral)
                                }
                            }

                            Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                                Label("Google AI Studio'dan ücretsiz anahtar al", systemImage: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.textSecondary)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Pro Mod — Google Gemini (BYOK)")
                    }
                    .listRowBackground(CinemaTheme.surface)

                    // 2. Hybrid Translation Engine & Auto Offline Fallback
                    Section("Hibrit Çeviri Motoru") {
                        Picker("Aktif Motor", selection: $appState.preferences.engineMode) {
                            ForEach(TranslationEngineMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }

                        Text(appState.preferences.engineMode.descriptionTR)
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.textSecondary)

                        Toggle("İnternet Kesilince Çevrimdışı Moda Geç", isOn: $appState.preferences.autoFallbackToOffline)
                            .tint(CinemaTheme.teal)

                        NavigationLink {
                            LanguagePackManagerView()
                        } label: {
                            HStack {
                                Label("Dil Paketleri Yönetimi", systemImage: "arrow.down.circle.fill")
                                    .foregroundStyle(CinemaTheme.teal)
                                Spacer()
                                Text("Çevrimdışı")
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.textSecondary)
                            }
                        }
                    }
                    .listRowBackground(CinemaTheme.surface)

                    // 3. Source & Target Languages + Context Profiles
                    Section("Dil ve Bağlam Ayarları") {
                        Picker("Kaynak Dil", selection: $appState.preferences.sourceLanguageCode) {
                            ForEach(LanguageOption.sourceOptions) { lang in
                                Text("\(lang.nameTR) (\(lang.shortTag))").tag(lang.code)
                            }
                        }

                        Picker("Hedef Çeviri Dili", selection: $appState.preferences.targetLanguageCode) {
                            ForEach(LanguageOption.targetOptions) { lang in
                                Text("\(lang.nameTR) (\(lang.nativeName))").tag(lang.code)
                            }
                        }

                        Picker("Bağlam Modu", selection: $appState.preferences.contextProfile) {
                            ForEach(TranslationContextProfile.allCases) { profile in
                                Label(profile.displayName, systemImage: profile.iconName).tag(profile)
                            }
                        }

                        if appState.preferences.sourceLanguageCode == "auto" {
                            Picker("Çevrimdışı Konuşma Dili", selection: $appState.preferences.speechLocaleForOfflineAuto) {
                                ForEach(LanguageOption.allLanguages) { lang in
                                    Text(lang.nameTR).tag(lang.localeIdentifier)
                                }
                            }
                        }
                    }
                    .listRowBackground(CinemaTheme.surface)

                    // 4. Floating Subtitles (PiP), Dynamic Island & Style Studio
                    Section("Altyazı Görünümü ve Yüzen Pencere") {
                        NavigationLink {
                            SubtitleStudioView()
                        } label: {
                            HStack {
                                Label("Altyazı Stil Stüdyosu", systemImage: "paintbrush.pointed.fill")
                                    .foregroundStyle(CinemaTheme.amber)
                                Spacer()
                                Text(appState.subtitleStyle.backgroundStyle.displayName)
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.textSecondary)
                            }
                        }

                        Toggle("Yayın Başlayınca PiP Otomatik Aç", isOn: $appState.preferences.autoLaunchPiPOnBroadcast)
                            .tint(CinemaTheme.teal)

                        Toggle("Dinamik Ada & Kilit Ekranı (Live Activity)", isOn: $appState.preferences.enableLiveActivity)
                            .tint(CinemaTheme.teal)

                        Toggle("Sistem Yayınına Mikrofonu da Ekle", isOn: $includeMicInBroadcast)
                            .tint(CinemaTheme.teal)
                            .onChange(of: includeMicInBroadcast) { _, newVal in
                                AppGroupConfig.sharedDefaults?.set(
                                    newVal,
                                    forKey: AppGroupConfig.DefaultsKeys.includeMicrophoneInBroadcast
                                )
                            }
                    }
                    .listRowBackground(CinemaTheme.surface)

                    // 5. Shortcuts / Deep Link Info
                    Section("Kısayol ve Paylaşım") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Özel URL Şeması")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.textSecondary)
                            Text("cevirmen://open?url=https://youtube.com/watch?v=...")
                                .font(.caption.monospaced())
                                .foregroundStyle(CinemaTheme.teal)
                                .textSelection(.enabled)
                            Text("Apple Kestirmeler (Shortcuts) ile Safari veya YouTube paylaşım menüsünden tek dokunuşla Linkle İzle sekmesini açabilirsiniz.")
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textSecondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(CinemaTheme.surface)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Ayarlar")
            .onAppear {
                apiKeyInput = KeychainManager.shared.loadGeminiAPIKey()
                includeMicInBroadcast = AppGroupConfig.sharedDefaults?.bool(forKey: AppGroupConfig.DefaultsKeys.includeMicrophoneInBroadcast) ?? false
            }
        }
    }

    private func saveAPIKey() {
        do {
            try KeychainManager.shared.saveGeminiAPIKey(apiKeyInput)
            apiTestSuccess = true
            apiTestStatus = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "API anahtarı Keychain'den silindi."
                : "API anahtarı Keychain'e güvenle kaydedildi."
        } catch {
            apiTestSuccess = false
            apiTestStatus = error.localizedDescription
        }
    }

    private func testConnection() async {
        saveAPIKey()
        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            apiTestSuccess = false
            apiTestStatus = "Lütfen önce bir Google Gemini API anahtarı girin."
            return
        }

        isTestingAPI = true
        apiTestStatus = nil
        do {
            let latency = try await appState.translationCoordinator.testGeminiConnection(apiKey: key)
            apiTestSuccess = true
            apiTestStatus = "Bağlantı başarılı! (\(appState.preferences.geminiModelName) • \(latency) ms)"
        } catch {
            apiTestSuccess = false
            apiTestStatus = error.localizedDescription
        }
        isTestingAPI = false
    }
}
