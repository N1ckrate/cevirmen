import Foundation
import SwiftUI
#if canImport(Translation)
import Translation
#endif

enum OfflineLanguagePackStatus: Equatable {
    case installed
    case downloadable
    case unsupported
    case requiresIOS18
    case checking

    var displayLabelTR: String {
        switch self {
        case .installed: return "İndirildi (Çevrimdışı Hazır)"
        case .downloadable: return "İndirilebilir"
        case .unsupported: return "Desteklenmiyor"
        case .requiresIOS18: return "iOS 18+ Gerekli"
        case .checking: return "Kontrol ediliyor..."
        }
    }
}

/// Bridges Apple's iOS 18 `Translation` framework (`TranslationSession` + `LanguageAvailability` + `.translationTask`)
/// so real-time audio/caption pipelines can invoke completely offline on-device translations asynchronously.
@MainActor
final class AppleOfflineTranslationBridge: ObservableObject {
    private struct PendingRequest {
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    enum BridgeError: LocalizedError {
        case requiresIOS18
        case sessionNotReady
        case translationFailed(String)

        var errorDescription: String? {
            switch self {
            case .requiresIOS18:
                return "Çevrimdışı Apple Dil Paketleri için iOS 18.0 veya üzeri gerekir."
            case .sessionNotReady:
                return "Çevrimdışı çeviri oturumu henüz hazırlanmadı. Dil Paketleri Yönetimi'nden dil paketini indirin."
            case .translationFailed(let msg):
                return "Çevrimdışı çeviri hatası: \(msg)"
            }
        }
    }

    @Published private(set) var isSessionActive: Bool = false
    @Published private(set) var activeSourceCode: String = "en"
    @Published private(set) var activeTargetCode: String = "tr"
    @Published var lastStatusMessage: String = ""

    private var configurationBox: Any?
    private var requestContinuation: AsyncStream<PendingRequest>.Continuation?
    private var requestStream: AsyncStream<PendingRequest>?

    init() {
        rebuildStream()
        configurePair(sourceCode: "en", targetCode: "tr")
    }

    private func rebuildStream() {
        var captured: AsyncStream<PendingRequest>.Continuation?
        let stream = AsyncStream<PendingRequest> { continuation in
            captured = continuation
        }
        self.requestStream = stream
        self.requestContinuation = captured
    }

    func configurePair(sourceCode: String, targetCode: String) {
        let effectiveSource = sourceCode == "auto" ? "en" : sourceCode
        activeSourceCode = effectiveSource
        activeTargetCode = targetCode

        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let sourceLang = Locale.Language(identifier: effectiveSource)
            let targetLang = Locale.Language(identifier: targetCode)
            let config = TranslationSession.Configuration(source: sourceLang, target: targetLang)
            configurationBox = config
            objectWillChange.send()
        }
        #endif
    }

    #if canImport(Translation)
    @available(iOS 18.0, *)
    var sessionConfiguration: TranslationSession.Configuration? {
        configurationBox as? TranslationSession.Configuration
    }

    @available(iOS 18.0, *)
    func triggerReconfiguration() {
        if var config = configurationBox as? TranslationSession.Configuration {
            config.invalidate()
            configurationBox = config
            objectWillChange.send()
        } else {
            configurePair(sourceCode: activeSourceCode, targetCode: activeTargetCode)
        }
    }

    @available(iOS 18.0, *)
    func runSessionLoop(with session: TranslationSession) async {
        isSessionActive = true
        defer { isSessionActive = false }

        guard let stream = requestStream else { return }
        for await request in stream {
            if Task.isCancelled {
                request.continuation.resume(throwing: CancellationError())
                continue
            }
            do {
                let response = try await session.translate(request.text)
                request.continuation.resume(returning: response.targetText)
            } catch {
                request.continuation.resume(throwing: BridgeError.translationFailed(error.localizedDescription))
            }
        }
    }
    #endif

    /// Translates `text` using the active on-device Apple `TranslationSession`.
    func translate(_ text: String, sourceCode: String, targetCode: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let effectiveSource = sourceCode == "auto" ? "en" : sourceCode
            if effectiveSource != activeSourceCode || targetCode != activeTargetCode {
                configurePair(sourceCode: effectiveSource, targetCode: targetCode)
                try? await Task.sleep(nanoseconds: 120_000_000)
            }

            guard let continuation = requestContinuation else {
                throw BridgeError.sessionNotReady
            }

            return try await withCheckedThrowingContinuation { checked in
                continuation.yield(PendingRequest(text: trimmed, continuation: checked))
            }
        } else {
            throw BridgeError.requiresIOS18
        }
        #else
        throw BridgeError.requiresIOS18
        #endif
    }

    /// Queries Apple's `LanguageAvailability` to see if a language pair is installed offline or downloadable.
    func checkAvailability(from source: LanguageOption, to target: LanguageOption) async -> OfflineLanguagePackStatus {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let availability = LanguageAvailability()
            let status = await availability.status(from: source.localeLanguage, to: target.localeLanguage)
            switch status {
            case .installed:
                return .installed
            case .supported:
                return .downloadable
            case .unsupported:
                return .unsupported
            @unknown default:
                return .unsupported
            }
        } else {
            return .requiresIOS18
        }
        #else
        return .requiresIOS18
        #endif
    }
}

/// Invisible SwiftUI host attached at the app root that provisions Apple's iOS 18 `TranslationSession`.
struct OfflineTranslationHostModifier: ViewModifier {
    @ObservedObject var bridge: AppleOfflineTranslationBridge

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            content.background(
                Color.clear
                    .frame(width: 0, height: 0)
                    .translationTask(bridge.sessionConfiguration) { session in
                        await bridge.runSessionLoop(with: session)
                    }
            )
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension View {
    func attachOfflineTranslationHost(bridge: AppleOfflineTranslationBridge) -> some View {
        modifier(OfflineTranslationHostModifier(bridge: bridge))
    }
}
