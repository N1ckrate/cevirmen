import Foundation
import SwiftData

@Model
final class TranscriptSession {
    var id: UUID
    var title: String
    var sourceType: String // "broadcast", "microphone", "direct_link"
    var sourceURL: String?
    var contextProfileRaw: String
    var engineUsed: String
    var startedAt: Date
    var endedAt: Date?
    var aiSummary: String?

    @Relationship(deleteRule: .cascade, inverse: \TranscriptEntry.session)
    var entries: [TranscriptEntry] = []

    init(
        id: UUID = UUID(),
        title: String,
        sourceType: String,
        sourceURL: String? = nil,
        contextProfileRaw: String = TranslationContextProfile.general.rawValue,
        engineUsed: String = TranslationEngineMode.geminiFlashStreaming.shortBadge,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        aiSummary: String? = nil
    ) {
        self.id = id
        self.title = title
        self.sourceType = sourceType
        self.sourceURL = sourceURL
        self.contextProfileRaw = contextProfileRaw
        self.engineUsed = engineUsed
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.aiSummary = aiSummary
    }

    var sortedEntries: [TranscriptEntry] {
        entries.sorted { lhs, rhs in
            if lhs.timestampSeconds != rhs.timestampSeconds {
                return lhs.timestampSeconds < rhs.timestampSeconds
            }
            return lhs.createdAt < rhs.createdAt
        }
    }

    var sourceDisplayLabel: String {
        switch sourceType {
        case "broadcast": return "Canlı Yayın"
        case "microphone": return "Ortam Mikrofonu"
        case "direct_link": return "Linkle İzle"
        default: return "Oturum"
        }
    }
}

@Model
final class TranscriptEntry {
    var id: UUID
    var timestampSeconds: Double
    var originalText: String
    var translatedText: String
    var detectedLanguageCode: String
    var createdAt: Date
    var session: TranscriptSession?

    init(
        id: UUID = UUID(),
        timestampSeconds: Double,
        originalText: String,
        translatedText: String,
        detectedLanguageCode: String = "OTO",
        createdAt: Date = Date(),
        session: TranscriptSession? = nil
    ) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.originalText = originalText
        self.translatedText = translatedText
        self.detectedLanguageCode = detectedLanguageCode
        self.createdAt = createdAt
        self.session = session
    }
}

@Model
final class VocabularyWord {
    var id: UUID
    var word: String
    var meaningTR: String
    var exampleOriginal: String
    var exampleTR: String
    var sourceLanguage: String
    var isMastered: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        word: String,
        meaningTR: String,
        exampleOriginal: String = "",
        exampleTR: String = "",
        sourceLanguage: String = "EN",
        isMastered: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.word = word
        self.meaningTR = meaningTR
        self.exampleOriginal = exampleOriginal
        self.exampleTR = exampleTR
        self.sourceLanguage = sourceLanguage
        self.isMastered = isMastered
        self.createdAt = createdAt
    }
}

enum TranscriptExporter {
    struct ExportableLine {
        let timestampSeconds: TimeInterval
        let originalText: String
        let translatedText: String
    }

    static func generateSRT(from entries: [TranscriptEntry], includeDualSubtitle: Bool = false) -> String {
        let lines = entries.map {
            ExportableLine(
                timestampSeconds: $0.timestampSeconds,
                originalText: $0.originalText,
                translatedText: $0.translatedText
            )
        }
        return generateSRT(from: lines, includeDualSubtitle: includeDualSubtitle)
    }

    static func generateSRT(from lines: [ExportableLine], includeDualSubtitle: Bool = false) -> String {
        var blocks: [String] = []
        for (index, line) in lines.enumerated() {
            let start = max(0, line.timestampSeconds)
            let nextStart = index + 1 < lines.count ? lines[index + 1].timestampSeconds : start + 3.5
            let end = max(start + 1.2, min(nextStart - 0.05, start + 6.0))

            var textBody = line.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            let originalTrimmed = line.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
            if includeDualSubtitle, !originalTrimmed.isEmpty, originalTrimmed != textBody {
                textBody = "\(originalTrimmed)\n\(textBody)"
            }

            let block = """
            \(index + 1)
            \(formatSRTTime(start)) --> \(formatSRTTime(end))
            \(textBody)
            """
            blocks.append(block)
        }
        return blocks.joined(separator: "\n\n") + (blocks.isEmpty ? "" : "\n")
    }

    static func generateTXT(title: String, entries: [TranscriptEntry], summary: String? = nil) -> String {
        var output: [String] = []
        output.append("Çevirmen Transkript — \(title)")
        output.append(String(repeating: "=", count: 44))
        output.append("")

        if let summary, !summary.isEmpty {
            output.append("YAPAY ZEKA ÖZETİ:")
            output.append(summary)
            output.append("")
            output.append(String(repeating: "-", count: 44))
            output.append("")
        }

        for entry in entries {
            let ts = formatDisplayTime(entry.timestampSeconds)
            if !entry.originalText.isEmpty && entry.originalText != entry.translatedText {
                output.append("[\(ts)] [\(entry.detectedLanguageCode)] \(entry.originalText)")
                output.append("[\(ts)] [TR] \(entry.translatedText)")
            } else {
                output.append("[\(ts)] \(entry.translatedText)")
            }
            output.append("")
        }

        return output.joined(separator: "\n")
    }

    static func formatSRTTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let totalMillis = Int((clamped * 1000.0).rounded())
        let hours = totalMillis / 3_600_000
        let minutes = (totalMillis % 3_600_000) / 60_000
        let secs = (totalMillis % 60_000) / 1_000
        let millis = totalMillis % 1_000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, millis)
    }

    static func formatDisplayTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
