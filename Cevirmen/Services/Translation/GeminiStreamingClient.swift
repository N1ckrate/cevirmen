import Foundation

/// Ultra-fast streaming HTTP SSE & REST client for Google's Gemini API (`gemini-2.5-flash`),
/// supporting direct audio translation, YouTube caption batch translation, AI session summarization,
/// tap-to-save vocabulary definitions, and one-tap API key verification.
final class GeminiStreamingClient {
    enum ClientError: LocalizedError {
        case missingAPIKey
        case invalidURL
        case httpError(Int, String)
        case emptyResponse
        case decodingFailed

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "Lütfen Ayarlar'dan Google Gemini API anahtarınızı ekleyin."
            case .invalidURL:
                return "Gemini API adresi oluşturulamadı."
            case .httpError(let code, let detail):
                return "Gemini API hatası (\(code)): \(detail)"
            case .emptyResponse:
                return "Gemini API boş yanıt döndürdü."
            case .decodingFailed:
                return "Gemini yanıtı ayrıştırılamadı."
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Tests API key validity and measures round-trip latency in milliseconds.
    func testConnection(apiKey: String, model: String = "gemini-2.5-flash") async throws -> Int {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let start = Date()
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": "Sadece 'OK' yaz."]]]
            ],
            "generationConfig": [
                "maxOutputTokens": 8,
                "temperature": 0.0
            ]
        ]

        _ = try await sendGenerateContent(model: model, apiKey: key, body: body)
        return max(1, Int(Date().timeIntervalSince(start) * 1000))
    }

    /// Streams WAV audio translation via `streamGenerateContent?alt=sse`.
    func translateAudioChunk(
        wavData: Data,
        preferences: TranslationPreferences,
        recentContext: [String],
        apiKey: String,
        onPartial: ((String) -> Void)? = nil
    ) async throws -> TranslationResult? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let start = Date()
        let systemPrompt = GeminiPromptBuilder.audioSubtitleSystemInstruction(
            preferences: preferences,
            recentContext: recentContext
        )

        let body: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        ["text": "Transcribe and translate this short audio clip into a live subtitle JSON."],
                        [
                            "inline_data": [
                                "mime_type": "audio/wav",
                                "data": wavData.base64EncodedString()
                            ]
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.15,
                "maxOutputTokens": 220,
                "responseMimeType": "application/json"
            ]
        ]

        let fullText = try await streamGenerateContent(
            model: preferences.geminiModelName,
            apiKey: key,
            body: body,
            onDelta: onPartial
        )
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        return GeminiPromptBuilder.parseSubtitleJSON(fullText, latencyMs: latencyMs)
    }

    /// Translates a single text line (e.g., from WebKit caption track or speech text).
    func translateSingleText(
        text: String,
        preferences: TranslationPreferences,
        recentContext: [String],
        apiKey: String
    ) async throws -> TranslationResult? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let start = Date()
        let prompt = GeminiPromptBuilder.singleTextTranslationPrompt(
            text: text,
            preferences: preferences,
            recentContext: recentContext
        )

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.15,
                "maxOutputTokens": 200,
                "responseMimeType": "application/json"
            ]
        ]

        let raw = try await sendGenerateContent(model: preferences.geminiModelName, apiKey: key, body: body)
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        return GeminiPromptBuilder.parseSubtitleJSON(raw, fallbackOriginal: text, latencyMs: latencyMs)
    }

    /// Batch-translates extracted video caption cues (such as YouTube timed-text) with context continuity.
    func translateCaptionBatch(
        cues: [TimedCaptionCue],
        preferences: TranslationPreferences,
        apiKey: String
    ) async throws -> [UUID: String] {
        guard !cues.isEmpty else { return [:] }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let prompt = GeminiPromptBuilder.captionBatchPrompt(cues: cues, preferences: preferences)
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.2,
                "maxOutputTokens": 2048,
                "responseMimeType": "application/json"
            ]
        ]

        let raw = try await sendGenerateContent(model: preferences.geminiModelName, apiKey: key, body: body)
        let cleaned = GeminiPromptBuilder.stripMarkdownCodeFences(raw)
        guard let data = GeminiPromptBuilder.extractJSONArrayData(from: cleaned) else {
            throw ClientError.decodingFailed
        }

        struct BatchItem: Decodable {
            let i: Int
            let t: String
        }

        let items = try JSONDecoder().decode([BatchItem].self, from: data)
        var mapping: [UUID: String] = [:]
        for item in items where item.i >= 0 && item.i < cues.count {
            mapping[cues[item.i].id] = item.t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return mapping
    }

    /// Generates an AI bullet-point summary of a recorded session ("Yayını / Videoyu Özetle").
    func summarizeTranscript(
        title: String,
        entries: [TranscriptEntry],
        targetLanguage: LanguageOption,
        model: String = "gemini-2.5-flash",
        apiKey: String
    ) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let condensed = entries.prefix(240).map { entry in
            "[\(TranscriptExporter.formatDisplayTime(entry.timestampSeconds))] \(entry.translatedText)"
        }.joined(separator: "\n")

        let prompt = GeminiPromptBuilder.summaryPrompt(
            title: title,
            transcript: condensed,
            targetLanguage: targetLanguage
        )

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.35,
                "maxOutputTokens": 1024
            ]
        ]

        return try await sendGenerateContent(model: model, apiKey: key, body: body)
    }

    /// Looks up a tapped word or phrase for the "Kelime Defteri" vocabulary book.
    func lookupVocabulary(
        term: String,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: LanguageOption,
        model: String = "gemini-2.5-flash",
        apiKey: String
    ) async throws -> VocabularyLookupResult {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClientError.missingAPIKey }

        let prompt = GeminiPromptBuilder.vocabularyLookupPrompt(
            term: term,
            contextSentence: contextSentence,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage
        )

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.2,
                "maxOutputTokens": 320,
                "responseMimeType": "application/json"
            ]
        ]

        let raw = try await sendGenerateContent(model: model, apiKey: key, body: body)
        let cleaned = GeminiPromptBuilder.stripMarkdownCodeFences(raw)
        guard let data = GeminiPromptBuilder.extractJSONObjectData(from: cleaned),
              let decoded = try? JSONDecoder().decode(VocabularyLookupResult.self, from: data) else {
            throw ClientError.decodingFailed
        }
        return decoded
    }

    // MARK: - Low-Level Transport

    private func sendGenerateContent(model: String, apiKey: String, body: [String: Any]) async throws -> String {
        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(cleanModel):generateContent?key=\(apiKey)") else {
            throw ClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw ClientError.httpError(http.statusCode, errText)
        }

        guard let text = extractCandidateText(from: data), !text.isEmpty else {
            throw ClientError.emptyResponse
        }
        return text
    }

    private func streamGenerateContent(
        model: String,
        apiKey: String,
        body: [String: Any],
        onDelta: ((String) -> Void)?
    ) async throws -> String {
        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(cleanModel):streamGenerateContent?alt=sse&key=\(apiKey)") else {
            throw ClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            var errorBody = Data()
            for try await byte in bytes {
                errorBody.append(byte)
                if errorBody.count > 4096 { break }
            }
            let errText = extractErrorMessage(from: errorBody) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw ClientError.httpError(http.statusCode, errText)
        }

        var accumulated = ""
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let jsonPart = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !jsonPart.isEmpty, jsonPart != "[DONE]",
                  let data = jsonPart.data(using: .utf8),
                  let delta = extractCandidateText(from: data) else {
                continue
            }
            accumulated += delta
            onDelta?(accumulated)
        }

        return accumulated
    }

    private func extractCandidateText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }

        let joined = parts.compactMap { $0["text"] as? String }.joined()
        return joined.isEmpty ? nil : joined
    }

    private func extractErrorMessage(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = root["error"] as? [String: Any],
              let message = error["message"] as? String else {
            return nil
        }
        return message
    }
}
