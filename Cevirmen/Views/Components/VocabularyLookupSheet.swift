import SwiftData
import SwiftUI

/// Interactive Tap-to-Save Vocabulary lookup sheet ("Kelime Defteri").
struct VocabularyLookupSheet: View {
    let request: VocabularyLookupRequest

    @EnvironmentObject private var appState: AppState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTerm: String
    @State private var isLoading = false
    @State private var result: VocabularyLookupResult?
    @State private var errorMessage: String?
    @State private var isSaved = false

    private var candidateTokens: [String] {
        let rawWords = request.contextSentence
            .components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters) }
            .filter { $0.count >= 2 }
        var unique: [String] = []
        for token in rawWords where !unique.contains(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) {
            unique.append(token)
        }
        return Array(unique.prefix(16))
    }

    init(request: VocabularyLookupRequest) {
        self.request = request
        _selectedTerm = State(initialValue: request.term)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CinemaTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // Select exact word or phrase from sentence
                        VStack(alignment: .leading, spacing: 8) {
                            Text("KELİME VEYA İFADE SEÇ")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.textSecondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(candidateTokens, id: \.self) { token in
                                        let isPicked = token.caseInsensitiveCompare(selectedTerm) == .orderedSame
                                        Button {
                                            selectedTerm = token
                                            Task { await fetchDefinition() }
                                        } label: {
                                            Text(token)
                                                .font(.subheadline.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(
                                                    isPicked ? CinemaTheme.teal : CinemaTheme.surfaceElevated,
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(isPicked ? CinemaTheme.background : CinemaTheme.textPrimary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        // Result Card
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text(selectedTerm)
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                                Text(request.sourceLanguage.uppercased())
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(CinemaTheme.amber.opacity(0.18), in: Capsule())
                                    .foregroundStyle(CinemaTheme.amber)
                            }

                            if isLoading {
                                HStack(spacing: 10) {
                                    ProgressView()
                                        .tint(CinemaTheme.teal)
                                    Text("Anlam ve örnek kullanım hazırlanıyor...")
                                        .font(.subheadline)
                                        .foregroundStyle(CinemaTheme.textSecondary)
                                }
                                .padding(.vertical, 12)
                            } else if let result {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Türkçe Anlamı")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(CinemaTheme.teal)
                                    Text(result.meaningTR)
                                        .font(.headline)
                                        .foregroundStyle(CinemaTheme.textPrimary)

                                    Divider().overlay(CinemaTheme.border)

                                    Text("Örnek Kullanım")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(CinemaTheme.amber)
                                    Text(result.exampleOriginal)
                                        .font(.subheadline)
                                        .foregroundStyle(CinemaTheme.textPrimary)
                                    Text(result.exampleTR)
                                        .font(.subheadline)
                                        .foregroundStyle(CinemaTheme.textSecondary)
                                }
                            } else if let errorMessage {
                                Text(errorMessage)
                                    .font(.subheadline)
                                    .foregroundStyle(CinemaTheme.coral)
                            }
                        }
                        .padding(16)
                        .cinemaCard()

                        // Save to Kelime Defteri Button
                        Button {
                            saveWord()
                        } label: {
                            HStack {
                                Image(systemName: isSaved ? "checkmark.circle.fill" : "bookmark.fill")
                                Text(isSaved ? "Kelime Defterine Kaydedildi" : "Kelime Defterine Kaydet")
                                    .font(.headline.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                isSaved ? CinemaTheme.surfaceElevated : CinemaTheme.teal,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .foregroundStyle(isSaved ? CinemaTheme.teal : CinemaTheme.background)
                        }
                        .disabled(result == nil || isSaved)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Kelime İncele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kapat") { dismiss() }
                        .foregroundStyle(CinemaTheme.teal)
                }
            }
            .task {
                await fetchDefinition()
            }
        }
    }

    private func fetchDefinition() async {
        isLoading = true
        isSaved = false
        errorMessage = nil
        do {
            result = try await appState.translationCoordinator.lookupVocabulary(
                term: selectedTerm,
                contextSentence: request.contextSentence,
                sourceLanguage: request.sourceLanguage
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func saveWord() {
        guard let result else { return }
        let word = VocabularyWord(
            word: result.word,
            meaningTR: result.meaningTR,
            exampleOriginal: result.exampleOriginal,
            exampleTR: result.exampleTR,
            sourceLanguage: result.sourceLanguage
        )
        modelContext.insert(word)
        try? modelContext.save()
        isSaved = true
    }
}
