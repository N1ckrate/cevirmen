import ActivityKit
import Foundation

public struct TranslationActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var translatedText: String
        public var originalText: String
        public var showDualSubtitle: Bool
        public var detectedLanguageCode: String
        public var targetLanguageCode: String
        public var engineLabel: String
        public var latencyMs: Int
        public var isActive: Bool
        public var updatedAt: Date

        public init(
            translatedText: String,
            originalText: String = "",
            showDualSubtitle: Bool = false,
            detectedLanguageCode: String = "OTO",
            targetLanguageCode: String = "TR",
            engineLabel: String = "Gemini",
            latencyMs: Int = 0,
            isActive: Bool = true,
            updatedAt: Date = Date()
        ) {
            self.translatedText = translatedText
            self.originalText = originalText
            self.showDualSubtitle = showDualSubtitle
            self.detectedLanguageCode = detectedLanguageCode
            self.targetLanguageCode = targetLanguageCode
            self.engineLabel = engineLabel
            self.latencyMs = latencyMs
            self.isActive = isActive
            self.updatedAt = updatedAt
        }
    }

    public var sessionTitle: String
    public var modeLabel: String

    public init(sessionTitle: String, modeLabel: String) {
        self.sessionTitle = sessionTitle
        self.modeLabel = modeLabel
    }
}
