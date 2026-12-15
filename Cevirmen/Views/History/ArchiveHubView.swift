import SwiftData
import SwiftUI

/// Combined Archive Hub offering searchable SwiftData Transcript History (Broadcast + Direct Link)
/// and the personal Tap-to-Save Vocabulary Book ("Kelime Defteri").
struct ArchiveHubView: View {
    enum Segment: Int, CaseIterable {
        case history = 0
        case vocabulary = 1

        var title: String {
            switch self {
            case .history: return "Transkript Geçmişi"
            case .vocabulary: return "Kelime Defteri"
            }
        }
    }

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TranscriptSession.startedAt, order: .reverse) private var sessions: [TranscriptSession]
    @Query(sort: \VocabularyWord.createdAt, order: .reverse) private var words: [VocabularyWord]

    @State private var selectedSegment: Segment = .history
    @State private var searchText: String = ""

    private var filteredSessions: [TranscriptSession] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return sessions }
        return sessions.filter { session in
            session.title.localizedCaseInsensitiveContains(q)
            || (session.aiSummary?.localizedCaseInsensitiveContains(q) ?? false)
            || session.entries.contains {
                $0.translatedText.localizedCaseInsensitiveContains(q)
                || $0.originalText.localizedCaseInsensitiveContains(q)
            }
        }
    }

    private var filteredWords: [VocabularyWord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return words }
        return words.filter {
            $0.word.localizedCaseInsensitiveContains(q)
            || $0.meaningTR.localizedCaseInsensitiveContains(q)
            || $0.exampleOriginal.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CinemaTheme.cinemaBackdrop.ignoresSafeArea()

                VStack(spacing: 12) {
                    Picker("Bölüm", selection: $selectedSegment) {
                        ForEach(Segment.allCases, id: \.self) { seg in
                            Text(seg.title).tag(seg)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    if selectedSegment == .history {
                        historyListView
                    } else {
                        vocabularyListView
                    }
                }
            }
            .navigationTitle(selectedSegment == .history ? "Transkript Arşivi" : "Kelime Defteri")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: selectedSegment == .history ? "Oturum veya altyazı ara..." : "Kelime veya anlam ara..."
            )
        }
    }

    // MARK: - Transcript Sessions

    @ViewBuilder
    private var historyListView: some View {
        if filteredSessions.isEmpty {
            ContentUnavailableView {
                Label("Henüz Kayıtlı Oturum Yok", systemImage: "text.bubble")
                    .foregroundStyle(CinemaTheme.textPrimary)
            } description: {
                Text("Canlı Çeviri veya Linkle İzle kullandığınızda tüm altyazılar otomatik olarak burada arşivlenir.")
                    .foregroundStyle(CinemaTheme.textSecondary)
            }
        } else {
            List {
                ForEach(filteredSessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(session.title)
                                    .font(.headline)
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(session.sourceDisplayLabel)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(CinemaTheme.teal.opacity(0.16), in: Capsule())
                                    .foregroundStyle(CinemaTheme.teal)
                            }

                            HStack(spacing: 10) {
                                Label("\(session.entries.count) satır", systemImage: "captions.bubble")
                                Label(session.engineUsed, systemImage: "sparkles")
                                if session.aiSummary != nil {
                                    Label("Özetli", systemImage: "doc.text.magnifyingglass")
                                        .foregroundStyle(CinemaTheme.amber)
                                }
                                Spacer()
                                Text(session.startedAt, style: .date)
                            }
                            .font(.caption2)
                            .foregroundStyle(CinemaTheme.textSecondary)
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(CinemaTheme.surface)
                }
                .onDelete { offsets in
                    for index in offsets {
                        modelContext.delete(filteredSessions[index])
                    }
                    try? modelContext.save()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Vocabulary Book ("Kelime Defteri")

    @ViewBuilder
    private var vocabularyListView: some View {
        if filteredWords.isEmpty {
            ContentUnavailableView {
                Label("Kelime Defterin Boş", systemImage: "bookmark.slash")
                    .foregroundStyle(CinemaTheme.textPrimary)
            } description: {
                Text("Canlı transkriptte veya Linkle İzle ekranında herhangi bir satıra dokunarak yabancı kelimeleri Türkçe anlamlarıyla kaydedebilirsiniz.")
                    .foregroundStyle(CinemaTheme.textSecondary)
            }
        } else {
            List {
                ForEach(filteredWords) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.word)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(item.isMastered ? CinemaTheme.textSecondary : CinemaTheme.textPrimary)
                                .strikethrough(item.isMastered, color: CinemaTheme.teal)

                            Text(item.sourceLanguage)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(CinemaTheme.amber.opacity(0.18), in: Capsule())
                                .foregroundStyle(CinemaTheme.amber)

                            Spacer()

                            Button {
                                item.isMastered.toggle()
                                try? modelContext.save()
                            } label: {
                                Image(systemName: item.isMastered ? "checkmark.seal.fill" : "circle")
                                    .foregroundStyle(item.isMastered ? CinemaTheme.teal : CinemaTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(item.meaningTR)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CinemaTheme.teal)

                        if !item.exampleOriginal.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.exampleOriginal)
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.textPrimary.opacity(0.9))
                                if !item.exampleTR.isEmpty {
                                    Text(item.exampleTR)
                                        .font(.caption)
                                        .foregroundStyle(CinemaTheme.textSecondary)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CinemaTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(CinemaTheme.surface)
                }
                .onDelete { offsets in
                    for index in offsets {
                        modelContext.delete(filteredWords[index])
                    }
                    try? modelContext.save()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }
}
