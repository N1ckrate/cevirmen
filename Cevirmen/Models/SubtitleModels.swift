import SwiftUI
import UIKit

enum SubtitleBackgroundStyle: String, CaseIterable, Codable, Identifiable {
    case transparent = "transparent"
    case translucentBox = "translucentBox"
    case outlinedText = "outlinedText"
    case classicCinema = "classicCinema"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .transparent:
            return "Şeffaf Arka Plan"
        case .translucentBox:
            return "Yarı Saydam Kutu"
        case .outlinedText:
            return "Dış Çizgili Metin"
        case .classicCinema:
            return "Klasik Sinema"
        }
    }

    var shortDescription: String {
        switch self {
        case .transparent:
            return "Sade gölgeli metin, arka plan kutusu yok"
        case .translucentBox:
            return "Koyu cam kutu ve ince kenarlık"
        case .outlinedText:
            return "Yüksek kontrastlı siyah konturlu metin"
        case .classicCinema:
            return "Tam siyah sinema bandı ve sarı/beyaz ton"
        }
    }
}

enum SubtitleFontWeightOption: String, CaseIterable, Codable, Identifiable {
    case regular
    case medium
    case semibold
    case bold

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .regular: return "Normal"
        case .medium: return "Orta"
        case .semibold: return "Yarı Kalın"
        case .bold: return "Kalın"
        }
    }

    var swiftUIWeight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    var uiKitWeight: UIFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

enum SubtitleColorPreset: String, CaseIterable, Codable, Identifiable {
    case pureWhite = "FFFFFF"
    case cinemaAmber = "FBBF24"
    case electricTeal = "2DD4BF"
    case softIce = "E2E8F0"
    case warmGold = "FDE047"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pureWhite: return "Sinema Beyazı"
        case .cinemaAmber: return "Sıcak Kehribar"
        case .electricTeal: return "Elektrik Turkuaz"
        case .softIce: return "Buz Grisi"
        case .warmGold: return "Klasik Sarı"
        }
    }

    var color: Color {
        Color(hexString: rawValue)
    }

    var uiColor: UIColor {
        UIColor(hexString: rawValue)
    }
}

struct SubtitleStyleConfig: Codable, Equatable {
    var fontSize: Double = 22
    var fontWeight: SubtitleFontWeightOption = .bold
    var textColorHex: String = SubtitleColorPreset.pureWhite.rawValue
    var backgroundStyle: SubtitleBackgroundStyle = .translucentBox
    var maxVisibleLines: Int = 2
    var enableFadeTransitions: Bool = true
    var showDualSubtitles: Bool = true

    var textColor: Color {
        Color(hexString: textColorHex)
    }

    var uiTextColor: UIColor {
        UIColor(hexString: textColorHex)
    }

    static let storageKey = "cevirmen.subtitleStyleConfig.v1"

    static func load() -> SubtitleStyleConfig {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(SubtitleStyleConfig.self, from: data) else {
            return SubtitleStyleConfig()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

struct LiveSubtitleLine: Identifiable, Equatable {
    let id: UUID
    let timestampSeconds: TimeInterval
    let originalText: String
    let translatedText: String
    let detectedLanguageCode: String
    let latencyMs: Int
    let isPartial: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        timestampSeconds: TimeInterval = 0,
        originalText: String,
        translatedText: String,
        detectedLanguageCode: String = "OTO",
        latencyMs: Int = 0,
        isPartial: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.originalText = originalText
        self.translatedText = translatedText
        self.detectedLanguageCode = detectedLanguageCode
        self.latencyMs = latencyMs
        self.isPartial = isPartial
        self.createdAt = createdAt
    }
}

struct TimedCaptionCue: Identifiable, Equatable, Codable {
    let id: UUID
    let startTime: TimeInterval
    let endTime: TimeInterval
    let originalText: String
    var translatedText: String?

    init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        originalText: String,
        translatedText: String? = nil
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.originalText = originalText
        self.translatedText = translatedText
    }
}

extension UIColor {
    convenience init(hexString: String, alpha: CGFloat = 1.0) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}
