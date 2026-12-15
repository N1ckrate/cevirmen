import SwiftData
import SwiftUI

@main
struct CevirmenApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(CinemaTheme.teal)
                .attachOfflineTranslationHost(bridge: appState.offlineBridge)
                .onOpenURL { url in
                    appState.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        appState.refreshClipboardDetection()
                    }
                }
                .sheet(item: $appState.activeVocabularyLookup) { request in
                    VocabularyLookupSheet(request: request)
                        .environmentObject(appState)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
                .alert(
                    "Bilgi",
                    isPresented: Binding(
                        get: { appState.alertErrorMessage != nil },
                        set: { if !$0 { appState.alertErrorMessage = nil } }
                    )
                ) {
                    Button("Tamam", role: .cancel) {
                        appState.alertErrorMessage = nil
                    }
                } message: {
                    Text(appState.alertErrorMessage ?? "")
                }
        }
        .modelContainer(for: [TranscriptSession.self, TranscriptEntry.self, VocabularyWord.self])
    }
}

struct RootTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            LiveTranslationView()
                .tabItem {
                    Label("Canlı Çeviri", systemImage: "waveform.badge.mic")
                }
                .tag(AppTab.live)

            DirectLinkPlayerView()
                .tabItem {
                    Label("Linkle İzle", systemImage: "play.rectangle.on.rectangle.fill")
                }
                .tag(AppTab.directLink)

            ArchiveHubView()
                .tabItem {
                    Label("Arşiv & Kelime", systemImage: "books.vertical.fill")
                }
                .tag(AppTab.archive)

            SettingsView()
                .tabItem {
                    Label("Ayarlar", systemImage: "slider.horizontal.3")
                }
                .tag(AppTab.settings)
        }
        .onAppear {
            appState.attachModelContext(modelContext)
            appState.refreshClipboardDetection()
            configureCinemaTabBarAppearance()
        }
    }

    private func configureCinemaTabBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 0.96)
        appearance.shadowColor = UIColor.white.withAlphaComponent(0.08)

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 0.96)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor(red: 0.957, green: 0.969, blue: 0.988, alpha: 1)]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(red: 0.957, green: 0.969, blue: 0.988, alpha: 1)]

        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }
}
