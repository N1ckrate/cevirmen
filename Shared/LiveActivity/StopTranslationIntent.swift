import ActivityKit
import AppIntents
import Foundation

/// Interactive Live Activity intent executed directly from the Dynamic Island or Lock Screen
/// to stop active subtitle translation and any running ReplayKit broadcast.
public struct StopTranslationIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Canlı Çeviriyi Durdur"
    public static var description = IntentDescription("Aktif canlı altyazı çevirisini ve sistem ses yakalamayı durdurur.")
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        if let defaults = AppGroupConfig.sharedDefaults {
            defaults.set(true, forKey: AppGroupConfig.DefaultsKeys.broadcastStopRequested)
            defaults.set(false, forKey: AppGroupConfig.DefaultsKeys.isBroadcastActive)
            defaults.synchronize()
        }

        DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.requestStopBroadcast)
        DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.stopAllTranslation)

        let stoppedState = TranslationActivityAttributes.ContentState(
            translatedText: "Çeviri durduruldu.",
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
                ActivityContent(state: stoppedState, staleDate: nil),
                dismissalPolicy: .immediate
            )
        }

        return .result()
    }
}
