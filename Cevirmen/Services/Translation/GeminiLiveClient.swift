import Foundation

/// Bidirectional WebSocket client for Google's Gemini Multimodal Live API (`BidiGenerateContent`),
/// streaming raw 16 kHz mono Int16 PCM chunks with sub-second live Turkish subtitle responses.
final class GeminiLiveClient {
    enum LiveError: LocalizedError {
        case invalidURL
        case missingAPIKey
        case disconnected(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Gemini Live WebSocket URL geçersiz."
            case .missingAPIKey: return "Google Gemini API anahtarı tanımlı değil."
            case .disconnected(let reason): return "Gemini Live bağlantısı kesildi: \(reason)"
            }
        }
    }

    var onSubtitle: ((TranslationResult, Bool) -> Void)?
    var onConnectionStateChanged: ((Bool) -> Void)?
    var onError: ((Error) -> Void)?

    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var isConnected = false
    private var isSetupComplete = false

    private var pendingPCM = Data()
    private let sendChunkBytes = 6_400 // 200ms @ 16kHz Int16 mono
    private var lastAudioSendDate = Date()
    private var accumulatedTurnText = ""
    private let queue = DispatchQueue(label: "com.cevirmen.gemini.live", qos: .userInitiated)

    func connect(apiKey: String, preferences: TranslationPreferences) async throws {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw LiveError.missingAPIKey }

        disconnect()

        var components = URLComponents(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")
        components?.queryItems = [URLQueryItem(name: "key", value: cleanKey)]
        guard let url = components?.url else { throw LiveError.invalidURL }

        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()

        let modelPath = preferences.geminiLiveModelName.hasPrefix("models/")
            ? preferences.geminiLiveModelName
            : "models/\(preferences.geminiLiveModelName)"

        let setupPayload: [String: Any] = [
            "setup": [
                "model": modelPath,
                "generationConfig": [
                    "responseModalities": ["TEXT"],
                    "temperature": 0.2
                ],
                "systemInstruction": [
                    "parts": [
                        ["text": GeminiPromptBuilder.liveWebSocketSystemInstruction(preferences: preferences)]
                    ]
                ]
            ]
        ]

        let setupData = try JSONSerialization.data(withJSONObject: setupPayload)
        guard let setupText = String(data: setupData, encoding: .utf8) else { return }
        try await task.send(.string(setupText))

        isConnected = true
        isSetupComplete = true
        onConnectionStateChanged?(true)

        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    func sendPCM16Audio(_ pcm16Data: Data) {
        guard isConnected, isSetupComplete, !pcm16Data.isEmpty else { return }
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingPCM.append(pcm16Data)
            guard self.pendingPCM.count >= self.sendChunkBytes else { return }

            let chunk = self.pendingPCM
            self.pendingPCM.removeAll(keepingCapacity: true)
            self.lastAudioSendDate = Date()

            let payload: [String: Any] = [
                "realtimeInput": [
                    "mediaChunks": [
                        [
                            "mimeType": "audio/pcm;rate=16000",
                            "data": chunk.base64EncodedString()
                        ]
                    ]
                ]
            ]

            guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
                  let jsonString = String(data: jsonData, encoding: .utf8),
                  let socket = self.webSocketTask else {
                return
            }

            socket.send(.string(jsonString)) { [weak self] error in
                if let error {
                    self?.onError?(error)
                }
            }
        }
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        isConnected = false
        isSetupComplete = false
        accumulatedTurnText = ""
        pendingPCM.removeAll(keepingCapacity: false)
        onConnectionStateChanged?(false)
    }

    private func receiveLoop() async {
        while !Task.isCancelled, let socket = webSocketTask {
            do {
                let message = try await socket.receive()
                switch message {
                case .string(let text):
                    handleServerMessage(Data(text.utf8))
                case .data(let data):
                    handleServerMessage(data)
                @unknown default:
                    break
                }
            } catch {
                if !Task.isCancelled {
                    isConnected = false
                    onConnectionStateChanged?(false)
                    onError?(LiveError.disconnected(error.localizedDescription))
                }
                break
            }
        }
    }

    private func handleServerMessage(_ data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if root["setupComplete"] != nil {
            isSetupComplete = true
            return
        }

        guard let serverContent = root["serverContent"] as? [String: Any] else { return }

        if let modelTurn = serverContent["modelTurn"] as? [String: Any],
           let parts = modelTurn["parts"] as? [[String: Any]] {
            for part in parts {
                if let chunkText = part["text"] as? String {
                    accumulatedTurnText += chunkText
                }
            }
        }

        let latency = max(40, Int(Date().timeIntervalSince(lastAudioSendDate) * 1000))
        let turnComplete = (serverContent["turnComplete"] as? Bool) ?? false

        if !accumulatedTurnText.isEmpty {
            if let parsed = GeminiPromptBuilder.parseSubtitleJSON(accumulatedTurnText, latencyMs: latency) {
                onSubtitle?(parsed, !turnComplete)
                if turnComplete {
                    accumulatedTurnText = ""
                }
            } else if turnComplete {
                accumulatedTurnText = ""
            }
        }
    }
}
