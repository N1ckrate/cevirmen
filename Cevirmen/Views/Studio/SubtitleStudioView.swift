import SwiftUI

/// Full Subtitle Styling Studio applied identically to both Picture-in-Picture
/// and the Embedded Player ("Linkle İzle"), featuring a live cinema preview card.
struct SubtitleStudioView: View {
    @EnvironmentObject private var appState: AppState
    @State private var sampleIndex = 0

    private let sampleLines: [(original: String, translated: String)] = [
        (
            "Wait, did you just see that clutch play in the final second?!",
            "Dur, son saniyedeki o efsane kurtarışı az önce gördün mü?!"
        ),
        (
            "This new architecture cuts streaming latency down to 200 milliseconds.",
            "Bu yeni mimari akış gecikmesini 200 milisaniyeye kadar düşürüyor."
        ),
        (
            "We didn't come this far just to turn back now.",
            "Buraya kadar sadece geri dönmek için gelmedik."
        )
    ]

    var body: some View {
        ZStack {
            CinemaTheme.cinemaBackdrop.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    // Live Cinema Preview Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Canlı Önizleme", systemImage: "sparkles.tv")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(CinemaTheme.teal)
                            Spacer()
                            Button {
                                sampleIndex = (sampleIndex + 1) % sampleLines.count
                            } label: {
                                Label("Geçişi Test Et", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.amber)
                            }
                        }

                        ZStack(alignment: .bottom) {
                            LinearGradient(
                                colors: [
                                    Color(hex: 0x0F172A),
                                    Color(hex: 0x1E293B),
                                    Color(hex: 0x090D16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .overlay(
                                Image(systemName: "film.stack")
                                    .font(.system(size: 54))
                                    .foregroundStyle(Color.white.opacity(0.06))
                                    .offset(y: -26)
                            )

                            let current = sampleLines[sampleIndex]
                            SubtitleOverlayView(
                                translatedText: current.translated,
                                originalText: current.original,
                                style: appState.subtitleStyle
                            )
                            .padding(.horizontal, 14)
                            .padding(.bottom, 16)
                        }
                        .frame(height: 185)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(CinemaTheme.teal.opacity(0.3), lineWidth: 1)
                        )

                        Text("Bu stil hem Yüzen PiP çubuğuna hem de Linkle İzle oynatıcısına anında uygulanır.")
                            .font(.caption2)
                            .foregroundStyle(CinemaTheme.textSecondary)
                    }
                    .padding(14)
                    .cinemaCard()

                    // Background Style Presets (4 Required Cinema Styles)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ARKA PLAN STİLİ")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(CinemaTheme.textSecondary)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(SubtitleBackgroundStyle.allCases) { preset in
                                let selected = appState.subtitleStyle.backgroundStyle == preset
                                Button {
                                    appState.subtitleStyle.backgroundStyle = preset
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(preset.displayName)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(selected ? CinemaTheme.teal : CinemaTheme.textPrimary)
                                            Spacer()
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(CinemaTheme.teal)
                                            }
                                        }
                                        Text(preset.shortDescription)
                                            .font(.caption2)
                                            .foregroundStyle(CinemaTheme.textSecondary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .padding(11)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        selected ? CinemaTheme.teal.opacity(0.12) : CinemaTheme.surfaceElevated,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(selected ? CinemaTheme.teal : CinemaTheme.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .cinemaCard()

                    // Typography & Layout Controls
                    VStack(alignment: .leading, spacing: 16) {
                        // Font Size
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Yazı Boyutu")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                                Text("\(Int(appState.subtitleStyle.fontSize)) pt")
                                    .font(.subheadline.monospacedDigit().weight(.bold))
                                    .foregroundStyle(CinemaTheme.teal)
                            }
                            Slider(value: $appState.subtitleStyle.fontSize, in: 14...32, step: 1)
                                .tint(CinemaTheme.teal)
                        }

                        Divider().overlay(CinemaTheme.border)

                        // Font Weight
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Yazı Kalınlığı")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CinemaTheme.textPrimary)
                            Picker("Kalınlık", selection: $appState.subtitleStyle.fontWeight) {
                                ForEach(SubtitleFontWeightOption.allCases) { weight in
                                    Text(weight.displayName).tag(weight)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        Divider().overlay(CinemaTheme.border)

                        // Text Color Swatches
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Metin Rengi")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CinemaTheme.textPrimary)

                            HStack(spacing: 12) {
                                ForEach(SubtitleColorPreset.allCases) { swatch in
                                    let isSelected = appState.subtitleStyle.textColorHex.caseInsensitiveCompare(swatch.rawValue) == .orderedSame
                                    Button {
                                        appState.subtitleStyle.textColorHex = swatch.rawValue
                                    } label: {
                                        VStack(spacing: 4) {
                                            Circle()
                                                .fill(swatch.color)
                                                .frame(width: 34, height: 34)
                                                .overlay(
                                                    Circle()
                                                        .stroke(isSelected ? CinemaTheme.teal : Color.white.opacity(0.25), lineWidth: isSelected ? 3 : 1)
                                                )
                                            Text(swatch.displayName.split(separator: " ").last.map(String.init) ?? "")
                                                .font(.system(size: 10))
                                                .foregroundStyle(isSelected ? CinemaTheme.teal : CinemaTheme.textSecondary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().overlay(CinemaTheme.border)

                        // Max Visible Lines (1-3)
                        Stepper(value: $appState.subtitleStyle.maxVisibleLines, in: 1...3) {
                            HStack {
                                Text("Maksimum Satır Sayısı")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Spacer()
                                Text("\(appState.subtitleStyle.maxVisibleLines) satır")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CinemaTheme.amber)
                            }
                        }

                        Divider().overlay(CinemaTheme.border)

                        Toggle(isOn: $appState.subtitleStyle.showDualSubtitles) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Çift Altyazı Modu")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Text("Orijinal dili Türkçe çevirinin hemen üstünde gösterir")
                                    .font(.caption2)
                                    .foregroundStyle(CinemaTheme.textSecondary)
                            }
                        }
                        .tint(CinemaTheme.teal)

                        Toggle(isOn: $appState.subtitleStyle.enableFadeTransitions) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Yumuşak Geçiş Animasyonu")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.textPrimary)
                                Text("Yeni altyazılar gelirken sinematik solma geçişi uygular")
                                    .font(.caption2)
                                    .foregroundStyle(CinemaTheme.textSecondary)
                            }
                        }
                        .tint(CinemaTheme.teal)
                    }
                    .padding(14)
                    .cinemaCard()

                    Button {
                        appState.subtitleStyle = SubtitleStyleConfig()
                    } label: {
                        Text("Varsayılan Stile Sıfırla")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CinemaTheme.coral)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .cinemaCard(cornerRadius: 12, strokeColor: CinemaTheme.coral.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
        }
        .navigationTitle("Altyazı Stil Stüdyosu")
        .navigationBarTitleDisplayMode(.inline)
    }
}
