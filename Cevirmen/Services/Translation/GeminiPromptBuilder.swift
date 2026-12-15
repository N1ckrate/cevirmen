import Foundation

struct TranslationResult: Sendable, Equatable {
    let originalText: String
    let translatedText: String
    let detectedLanguageCode: String
    let latencyMs: Int
}

struct VocabularyLookupResult: Codable, Sendable, Equatable {
    let word: String
    let meaningTR: String
    let exampleOriginal: String
    let exampleTR: String
    let sourceLanguage: String
}

enum GeminiPromptBuilder {
    static func audioSubtitleSystemInstruction(
        preferences: TranslationPreferences,
        recentContext: [String]
    ) -> String {
        let targetLang = preferences.targetLanguage
        let sourceInstruction: String
        if preferences.sourceLanguageCode == "auto" {
            sourceInstruction = "Automatically detect the spoken source language (English, German, Spanish, Japanese, Korean, French, Russian, etc.)."
        } else {
            sourceInstruction = "The spoken source language is \(preferences.sourceLanguage.nativeName) (\(preferences.sourceLanguage.code.uppercased()))."
        }

        let contextBlock: String
        if recentContext.isEmpty {
            contextBlock = "No previous subtitle lines yet."
        } else {
            let joined = recentContext.suffix(4).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            contextBlock = "Recent translated lines for continuity (DO NOT repeat these, only maintain context and flow):\n\(joined)"
        }

        return """
        You are Çevirmen, an ultra-fast real-time cinema subtitle translator.
        \(sourceInstruction)
        Target subtitle language: \(targetLang.nativeName) (\(targetLang.nameTR), ISO: \(targetLang.code.uppercased())).
        Domain context: \(preferences.contextProfile.displayName). \(preferences.contextProfile.promptGuidance)

        \(contextBlock)

        STRICT OUTPUT RULES:
        1. Listen carefully to the audio. If there is only silence, background music, or unintelligible noise, return ONLY: {"lang":"","original":"","translation":""}
        2. Otherwise return ONLY a single compact JSON object with NO markdown fences and NO extra explanation:
           {"lang":"<2-letter ISO source code e.g. EN>","original":"<concise transcript in original spoken language>","translation":"<natural, idiomatic \(targetLang.nativeName) subtitle>"}
        3. Keep subtitles concise, cinema-readable, idiomatic, and grammatically natural in \(targetLang.nativeName). Never output literal awkward word-for-word translations.
        4. Preserve sentence continuity across chunks without repeating already translated sentences.
        """
    }

    static func liveWebSocketSystemInstruction(preferences: TranslationPreferences) -> String {
        let targetLang = preferences.targetLanguage
        let sourceRule = preferences.sourceLanguageCode == "auto"
            ? "Auto-detect the spoken language."
            : "Source language is \(preferences.sourceLanguage.nativeName)."

        return """
        You are Çevirmen Live, a real-time livestream subtitle translator.
        \(sourceRule)
        Translate every spoken phrase directly into clean, natural, idiomatic \(targetLang.nativeName) (\(targetLang.nameTR)) subtitles.
        Context profile: \(preferences.contextProfile.displayName) — \(preferences.contextProfile.promptGuidance)
        Output ONLY one single-line JSON per spoken utterance with NO markdown:
        {"lang":"EN","original":"original phrase","translation":"idiomatic \(targetLang.nativeName) subtitle"}
        If there is silence or only music, output nothing.
        """
    }

    static func captionBatchPrompt(
        cues: [TimedCaptionCue],
        preferences: TranslationPreferences
    ) -> String {
        let targetLang = preferences.targetLanguage
        let lines = cues.enumerated().map { idx, cue in
            "\(idx)|\(cue.originalText.replacingOccurrences(of: "\n", with: " "))"
        }.joined(separator: "\n")

        return """
        Translate the following numbered video subtitle lines into natural, idiomatic \(targetLang.nativeName) (\(targetLang.nameTR)).
        Context profile: \(preferences.contextProfile.displayName). \(preferences.contextProfile.promptGuidance)
        Preserve timing context and continuity across lines.
        Return ONLY a JSON array of objects in the exact same order, with NO markdown code blocks:
        [{"i":0,"t":"translated text"}, ...]

        Lines:
        \(lines)
        """
    }

    static func singleTextTranslationPrompt(
        text: String,
        preferences: TranslationPreferences,
        recentContext: [String]
    ) -> String {
        let targetLang = preferences.targetLanguage
        let contextHint = recentContext.isEmpty ? "" : "Previous context:\n\(recentContext.suffix(3).joined(separator: "\n"))\n\n"
        return """
        \(contextHint)Translate the following subtitle line into clean, natural, idiomatic \(targetLang.nativeName) (\(targetLang.nameTR)).
        Context profile: \(preferences.contextProfile.displayName). \(preferences.contextProfile.promptGuidance)
        Return ONLY JSON without markdown:
        {"lang":"<2-letter source code>","original":"<original>","translation":"<natural translation>"}

        Line: \(text)
        """
    }

    static func summaryPrompt(title: String, transcript: String, targetLanguage: LanguageOption) -> String {
        """
        Aşağıdaki video/canlı yayın transkriptini \(targetLanguage.nameTR) (\(targetLanguage.nativeName)) dilinde özetle.
        Başlık: \(title)

        Kurallar:
        - Önce 1-2 cümlelik genel bir özet yaz.
        - Ardından "Öne Çıkan Noktalar" başlığı altında 4 ila 7 maddelik net, bilgi yoğun madde işaretli (•) özet çıkar.
        - Gereksiz dolgu cümleleri kullanma, doğrudan içerikteki önemli bilgi ve kararları aktar.

        Transkript:
        \(transcript)
        """
    }

    static func vocabularyLookupPrompt(
        term: String,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: LanguageOption
    ) -> String {
        """
        Explain the word or phrase "\(term)" as used in this video subtitle sentence:
        "\(contextSentence)"

        Respond in \(targetLanguage.nameTR) (\(targetLanguage.nativeName)).
        Return ONLY valid JSON with NO markdown code blocks:
        {
          "word": "\(term)",
          "meaningTR": "Clear, natural meaning in \(targetLanguage.nameTR) (1-2 concise phrases)",
          "exampleOriginal": "A short natural example sentence in the source language (\(sourceLanguage))",
          "exampleTR": "Natural \(targetLanguage.nameTR) translation of the example sentence",
          "sourceLanguage": "\(sourceLanguage)"
        }
        """
    }

    /// Parses Gemini's JSON subtitle output even if wrapped in markdown fences or slightly noisy text.
    static func parseSubtitleJSON(_ rawText: String, fallbackOriginal: String = "", latencyMs: Int) -> TranslationResult? {
        let cleaned = stripMarkdownCodeFences(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        if let jsonData = extractJSONObjectData(from: cleaned),
           let decoded = try? JSONDecoder().decode(RawSubtitlePayload.self, from: jsonData) {
            let translation = decoded.translation.trimmingCharacters(in: .whitespacesAndNewlines)
            let original = decoded.original.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !translation.isEmpty else { return nil }
            let lang = decoded.lang.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return TranslationResult(
                originalText: original.isEmpty ? fallbackOriginal : original,
                translatedText: translation,
                detectedLanguageCode: lang.isEmpty ? "OTO" : lang,
                latencyMs: latencyMs
            )
        }

        // Graceful plain-text fallback if model returned a clean subtitle sentence without JSON
        if !cleaned.hasPrefix("{") && cleaned.count >= 2 && cleaned.count <= 260 {
            return TranslationResult(
                originalText: fallbackOriginal,
                translatedText: cleaned,
                detectedLanguageCode: "OTO",
                latencyMs: latencyMs
            )
        }

        return nil
    }

    static func stripMarkdownCodeFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```") {
            if let firstNewline = result.firstIndex(of: "\n") {
                result = String(result[result.index(after: firstNewline)...])
            }
            if result.hasSuffix("```") {
                result = String(result.dropLast(3))
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractJSONObjectData(from text: String) -> Data? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start <= end else {
            return nil
        }
        return String(text[start...end]).data(using: .utf8)
    }

    static func extractJSONArrayData(from text: String) -> Data? {
        guard let start = text.firstIndex(of: "["),
              let end = text.lastIndex(of: "]"),
              start <= end else {
            return nil
        }
        return String(text[start...end]).data(using: .utf8)
    }

    private struct RawSubtitlePayload: Decodable {
        let lang: String
        let original: String
        let translation: String

        enum CodingKeys: String, CodingKey {
            case lang, original, translation
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            lang = (try? container.decode(String.self, forKey: .lang)) ?? ""
            original = (try? container.decode(String.self, forKey: .original)) ?? ""
            translation = (try? container.decode(String.self, forKey: .translation)) ?? ""
        }
    }
}
