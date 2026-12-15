import Foundation

enum TranslationEngineMode: String, CaseIterable, Codable, Identifiable {
    case geminiLive = "gemini_live"
    case geminiFlashStreaming = "gemini_flash"
    case offlineApple = "offline_apple"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .geminiLive:
            return "Gemini Live (WebSocket)"
        case .geminiFlashStreaming:
            return "Gemini 2.5 Flash (Akış)"
        case .offlineApple:
            return "Çevrimdışı (Apple On-Device)"
        }
    }

    var shortBadge: String {
        switch self {
        case .geminiLive: return "Gemini Live"
        case .geminiFlashStreaming: return "Gemini 2.5"
        case .offlineApple: return "Çevrimdışı"
        }
    }

    var descriptionTR: String {
        switch self {
        case .geminiLive:
            return "WebSocket üzerinden sürekli PCM ses akışıyla en düşük gecikmeli yapay zeka çevirisi."
        case .geminiFlashStreaming:
            return "Ultra hızlı Gemini 2.5 Flash HTTP akışı ile yüksek doğrulukta doğal altyazılar."
        case .offlineApple:
            return "İnternet ve API anahtarı olmadan cihaz içi SFSpeechRecognizer + Apple Translation."
        }
    }

    var requiresInternet: Bool {
        self != .offlineApple
    }
}

enum TranslationContextProfile: String, CaseIterable, Codable, Identifiable {
    case general = "general"
    case gamingLivestream = "gaming"
    case techSoftware = "tech"
    case cinemaSeries = "cinema"
    case academicDocumentary = "academic"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .general: return "Genel / Günlük"
        case .gamingLivestream: return "Oyun & Canlı Yayın"
        case .techSoftware: return "Yazılım & Teknoloji"
        case .cinemaSeries: return "Film & Dizi"
        case .academicDocumentary: return "Akademik / Belgesel"
        }
    }

    var iconName: String {
        switch self {
        case .general: return "bubble.left.and.bubble.right.fill"
        case .gamingLivestream: return "gamecontroller.fill"
        case .techSoftware: return "chevron.left.forwardslash.chevron.right"
        case .cinemaSeries: return "film.fill"
        case .academicDocumentary: return "graduationcap.fill"
        }
    }

    var promptGuidance: String {
        switch self {
        case .general:
            return "Use natural, idiomatic everyday speech. Preserve speaker tone, humor, and contractions."
        case .gamingLivestream:
            return "This is a gaming or Twitch/Kick/YouTube livestream. Keep popular gaming callouts and streamer slang natural in Turkish (e.g., clutch, nerf, buff, ulti, push, gg) rather than awkward literal translations."
        case .techSoftware:
            return "This is a software engineering or technology talk. Preserve standard technical terms cleanly (e.g., API, deploy, commit, latency, framework, shader, cache) while making explanations fluent and precise."
        case .cinemaSeries:
            return "This is a film, series, or dramatic scene. Prioritize cinematic subtitle rhythm, emotional subtext, idioms, and concise phrasing readable in 1-2 lines."
        case .academicDocumentary:
            return "This is an academic lecture or documentary. Maintain accurate scientific, historical, and formal terminology with clear, well-structured sentences."
        }
    }
}

enum AudioCaptureSourceMode: String, CaseIterable, Identifiable {
    case systemBroadcast = "broadcast"
    case ambientMicrophone = "microphone"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .systemBroadcast: return "Sistem Sesi (Yayın)"
        case .ambientMicrophone: return "Ortam Mikrofonu"
        }
    }

    var iconName: String {
        switch self {
        case .systemBroadcast: return "record.circle.fill"
        case .ambientMicrophone: return "mic.fill"
        }
    }
}

struct LanguageOption: Identifiable, Hashable, Codable {
    let code: String          // "auto", "tr", "en", "de", ...
    let localeIdentifier: String // "en-US", "tr-TR", ...
    let nameTR: String
    let nativeName: String
    let shortTag: String

    var id: String { code }

    var localeLanguage: Locale.Language {
        Locale.Language(identifier: code == "auto" ? "en" : code)
    }

    static let autoDetect = LanguageOption(
        code: "auto",
        localeIdentifier: "en-US",
        nameTR: "Otomatik Algıla",
        nativeName: "Auto",
        shortTag: "OTO"
    )

    static let turkish = LanguageOption(
        code: "tr",
        localeIdentifier: "tr-TR",
        nameTR: "Türkçe",
        nativeName: "Türkçe",
        shortTag: "TR"
    )

    static let allLanguages: [LanguageOption] = [
        LanguageOption(code: "tr", localeIdentifier: "tr-TR", nameTR: "Türkçe", nativeName: "Türkçe", shortTag: "TR"),
        LanguageOption(code: "en", localeIdentifier: "en-US", nameTR: "İngilizce", nativeName: "English", shortTag: "EN"),
        LanguageOption(code: "de", localeIdentifier: "de-DE", nameTR: "Almanca", nativeName: "Deutsch", shortTag: "DE"),
        LanguageOption(code: "es", localeIdentifier: "es-ES", nameTR: "İspanyolca", nativeName: "Español", shortTag: "ES"),
        LanguageOption(code: "fr", localeIdentifier: "fr-FR", nameTR: "Fransızca", nativeName: "Français", shortTag: "FR"),
        LanguageOption(code: "ja", localeIdentifier: "ja-JP", nameTR: "Japonca", nativeName: "日本語", shortTag: "JA"),
        LanguageOption(code: "ko", localeIdentifier: "ko-KR", nameTR: "Korece", nativeName: "한국어", shortTag: "KO"),
        LanguageOption(code: "ru", localeIdentifier: "ru-RU", nameTR: "Rusça", nativeName: "Русский", shortTag: "RU"),
        LanguageOption(code: "it", localeIdentifier: "it-IT", nameTR: "İtalyanca", nativeName: "Italiano", shortTag: "IT"),
        LanguageOption(code: "pt", localeIdentifier: "pt-BR", nameTR: "Portekizce", nativeName: "Português", shortTag: "PT"),
        LanguageOption(code: "ar", localeIdentifier: "ar-SA", nameTR: "Arapça", nativeName: "العربية", shortTag: "AR"),
        LanguageOption(code: "zh", localeIdentifier: "zh-CN", nameTR: "Çince", nativeName: "中文", shortTag: "ZH"),
        LanguageOption(code: "nl", localeIdentifier: "nl-NL", nameTR: "Felemenkçe", nativeName: "Nederlands", shortTag: "NL"),
        LanguageOption(code: "pl", localeIdentifier: "pl-PL", nameTR: "Lehçe", nativeName: "Polski", shortTag: "PL")
    ]

    static var sourceOptions: [LanguageOption] {
        [autoDetect] + allLanguages
    }

    static var targetOptions: [LanguageOption] {
        allLanguages
    }

    static func find(code: String) -> LanguageOption {
        if code == "auto" { return autoDetect }
        return allLanguages.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }) ?? .turkish
    }
}

struct TranslationPreferences: Codable, Equatable {
    var engineMode: TranslationEngineMode = .geminiFlashStreaming
    var sourceLanguageCode: String = "auto"
    var targetLanguageCode: String = "tr"
    var contextProfile: TranslationContextProfile = .general
    var autoFallbackToOffline: Bool = true
    var autoLaunchPiPOnBroadcast: Bool = true
    var enableLiveActivity: Bool = true
    var geminiModelName: String = "gemini-2.5-flash"
    var geminiLiveModelName: String = "gemini-2.0-flash-live-001"
    var speechLocaleForOfflineAuto: String = "en-US"

    var sourceLanguage: LanguageOption {
        LanguageOption.find(code: sourceLanguageCode)
    }

    var targetLanguage: LanguageOption {
        LanguageOption.find(code: targetLanguageCode)
    }

    static let storageKey = "cevirmen.translationPreferences.v1"

    static func load() -> TranslationPreferences {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(TranslationPreferences.self, from: data) else {
            return TranslationPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
