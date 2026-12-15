import SwiftData
import SwiftUI
import UIKit

/// Session detail screen featuring one-tap Gemini AI Summarization ("Yayını / Videoyu Özetle"),
/// `.SRT` & `.TXT` file exports, clipboard copy, and tap-to-save vocabulary inspection.
struct SessionDetailView: View {
    @Bindable var session: TranscriptSession

    @EnvironmentObject private var appState: AppState
    @Environment(\.modelContext) private var modelContext

    @State private var isSummarizing = false
    @State private var summaryError: String?
    @State private var copiedToast = false
    @State private var srtExportURL: URL?
    @State private var txtExportURL: URL?

    private var entries: [TranscriptEntry] {
        session.sortedEntries
    }

    var body: some View {
        ZStack {
            CinemaTheme.cinemaBackdrop.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Metadata & Export Action Bar
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(session.sourceDisplayLabel, systemImage: "film.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.teal)
                            Spacer()
                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textSecondary)
                        }

                        if let url = session.sourceURL, !url.isEmpty {
                            Text(url)
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textMuted)
                                .lineLimit(1)
                        }

                        // Export Buttons (.SRT, .TXT, Clipboard)
                        HStack(spacing: 8) {
                            if let srtExportURL {
                                ShareLink(item: srtExportURL) {
                                    exportPill(title: ".SRT İndir", icon: "captions.bubble.fill", color: CinemaTheme.teal)
                                }
                            }

                            if let txtExportURL {
                                ShareLink(item: txtExportURL) {
                                    exportPill(title: ".TXT İndir", icon: "doc.text.fill", color: CinemaTheme.amber)
                                }
                            }

                            Button {
                                let txt = TranscriptExporter.generateTXT(
                                    title: session.title,
                                    entries: entries,
                                    summary: session.aiSummary
                                )
                                UIPasteboard.general.string = txt
                                copiedToast = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    copiedToast = false
                                }
                            } label: {
                                exportPill(
                                    title: copiedToast ? "Kopyalandı" : "Kopyala",
                                    icon: copiedToast ? "checkmark" : "doc.on.doc",
                                    color: CinemaTheme.textPrimary
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .cinemaCard()

                    // One-Tap AI Video / Livestream Summary Card ("Yayını / Videoyu Özetle")
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Yapay Zeka Özeti", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(CinemaTheme.amber)
                            Spacer()
                            Button {
                                Task { await generateSummary() }
                            } label: {
                                HStack(spacing: 6) {
                                    if isSummarizing {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                            .tint(CinemaTheme.background)
                                    } else {
                                        Image(systemName: "wand.and.stars")
                                    }
                                    Text(session.aiSummary == nil ? "Yayını / Videoyu Özetle" : "Yeniden Özetle")
                                        .font(.caption.weight(.bold))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(CinemaTheme.warmGradient, in: Capsule())
                                .foregroundStyle(CinemaTheme.background)
                            }
                            .disabled(isSummarizing || entries.isEmpty)
                        }

                        if let summary = session.aiSummary, !summary.isEmpty {
                            Text(summary)
                                .font(.subheadline)
                                .foregroundStyle(CinemaTheme.textPrimary)
                                .textSelection(.enabled)
                        } else if let summaryError {
                            Text(summaryError)
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.coral)
                        } else {
                            Text("İzlediğiniz video veya canlı yayının önemli noktalarını Gemini ile tek dokunuşta maddeler halinde özetleyin.")
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.textSecondary)
                        }
                    }
                    .padding(14)
                    .cinemaCard(strokeColor: CinemaTheme.amber.opacity(0.32))

                    // Timestamped Transcript Entries
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("TRANSKRİPT (\(entries.count) SATIR)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.textSecondary)
                            Spacer()
                            Text("Kelime kaydetmek için dokun")
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.textMuted)
                        }

                        LazyVStack(spacing: 8) {
                            ForEach(entries) { entry in
                                Button {
                                    let sentence = entry.originalText.isEmpty ? entry.translatedText : entry.originalText
                                    let term = sentence.split(separator: " ").map(String.init).first(where: { $0.count >= 4 }) ?? sentence
                                    appState.openVocabularyLookup(
                                        term: term,
                                        sentence: sentence,
                                        sourceLanguage: entry.detectedLanguageCode
                                    )
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(TranscriptExporter.formatDisplayTime(entry.timestampSeconds))
                                                .font(.caption2.monospacedDigit().weight(.bold))
                                                .foregroundStyle(CinemaTheme.teal)
                                            Text(entry.detectedLanguageCode)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(CinemaTheme.amber)
                                            Spacer()
                                            Image(systemName: "bookmark.badge.plus")
                                                .font(.caption2)
                                                .foregroundStyle(CinemaTheme.textMuted)
                                        }
                                        if !entry.originalText.isEmpty && entry.originalText != entry.translatedText {
                                            Text(entry.originalText)
                                                .font(.caption)
                                                .foregroundStyle(CinemaTheme.textSecondary)
                                        }
                                        Text(entry.translatedText)
                                            .font(.subheadline)
                                            .foregroundStyle(CinemaTheme.textPrimary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(11)
                                    .background(CinemaTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(CinemaTheme.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            prepareExportFiles()
        }
    }

    private func exportPill(title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption)
            Text(title)
                .font(.caption.weight(.bold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(CinemaTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .foregroundStyle(color)
    }

    private func generateSummary() async {
        isSummarizing = true
        summaryError = nil
        do {
            let result = try await appState.translationCoordinator.summarizeSession(session)
            session.aiSummary = result
            try? modelContext.save()
            prepareExportFiles()
        } catch {
            summaryError = error.localizedDescription
        }
        isSummarizing = false
    }

    private func prepareExportFiles() {
        let safeBase = session.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = safeBase.isEmpty ? "Cevirmen_Transkript" : safeBase
        let tempDir = FileManager.default.temporaryDirectory

        let srtContent = TranscriptExporter.generateSRT(
            from: entries,
            includeDualSubtitle: appState.subtitleStyle.showDualSubtitles
        )
        let srtURL = tempDir.appendingPathComponent("\(prefix).srt")
        try? srtContent.write(to: srtURL, atomically: true, encoding: .utf8)
        self.srtExportURL = srtURL

        let txtContent = TranscriptExporter.generateTXT(
            title: session.title,
            entries: entries,
            summary: session.aiSummary
        )
        let txtURL = tempDir.appendingPathComponent("\(prefix).txt")
        try? txtContent.write(to: txtURL, atomically: true, encoding: .utf8)
        self.txtExportURL = txtURL
    }
}
