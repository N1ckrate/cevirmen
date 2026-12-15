import ActivityKit
import Foundation

/// Mirrors real-time translated subtitles, language badge, and latency onto iOS Dynamic Island
/// and Lock Screen via `ActivityKit`.
@MainActor
final class LiveActivityManager: ObservableObject {
    @Published private(set) var isActivityActive: Bool = false

    private var currentActivity: Activity<TranslationActivityAttributes>?
    private var lastUpdateDate: Date = .distantPast

    func start(sessionTitle: String, modeLabel: String, targetLanguageCode: String, engineLabel: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        Task {
            await endAll()
            let attributes = TranslationActivityAttributes(
                sessionTitle: sessionTitle,
                modeLabel: modeLabel
            )
            let initialState = TranslationActivityAttributes.ContentState(
                translatedText: "Canlı çeviri aktif — ses dinleniyor...",
                originalText: "",
                showDualSubtitle: false,
                detectedLanguageCode: "OTO",
                targetLanguageCode: targetLanguageCode,
                engineLabel: engineLabel,
                latencyMs: 0,
                isActive: true
            )

            do {
                let activity = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: initialState, staleDate: nil),
                    pushType: nil
                )
                self.currentActivity = activity
                self.isActivityActive = true
            } catch {
                print("[LiveActivityManager] Failed to start Live Activity: \(error.localizedDescription)")
            }
        }
    }

    func update(
        translatedText: String,
        originalText: String,
        showDualSubtitle: Bool,
        detectedLanguageCode: String,
        targetLanguageCode: String,
        engineLabel: String,
        latencyMs: Int
    ) {
        guard let activity = currentActivity else { return }
        // Throttle updates slightly to stay responsive while conserving battery
        let now = Date()
        guard now.timeIntervalSince(lastUpdateDate) >= 0.35 else { return }
        lastUpdateDate = now

        let state = TranslationActivityAttributes.ContentState(
            translatedText: translatedText,
            originalText: originalText,
            showDualSubtitle: showDualSubtitle,
            detectedLanguageCode: detectedLanguageCode,
            targetLanguageCode: targetLanguageCode,
            engineLabel: engineLabel,
            latencyMs: latencyMs,
            isActive: true,
            updatedAt: now
        )

        Task {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func endAll() async {
        let finalState = TranslationActivityAttributes.ContentState(
            translatedText: "Oturum sona erdi.",
            originalText: "",
            showDualSubtitle: false,
            detectedLanguageCode: "—",
            targetLanguageCode: "TR",
            engineLabel: "Durduruldu",
            latencyMs: 0,
            isActive: false
        )

        for activity in Activity<TranslationActivityAttributes>.activities {
            await activity.end(
                ActivityContent(state: finalState, staleDate: nil),
                dismissalPolicy: .immediate
            )
        }
        currentActivity = nil
        isActivityActive = false
    }
}
