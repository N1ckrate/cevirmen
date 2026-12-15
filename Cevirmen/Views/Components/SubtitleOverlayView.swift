import SwiftUI

/// Cinema subtitle overlay shared identically between the Embedded Video Player ("Linkle İzle")
/// and the Subtitle Styling Studio preview card.
struct SubtitleOverlayView: View {
    let translatedText: String
    let originalText: String
    let style: SubtitleStyleConfig
    var onWordTap: ((String, String) -> Void)? = nil

    private var shouldShowDual: Bool {
        let orig = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tr = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return style.showDualSubtitles && !orig.isEmpty && orig != tr
    }

    private var effectiveTextColor: Color {
        if style.backgroundStyle == .classicCinema && style.textColorHex == SubtitleColorPreset.pureWhite.rawValue {
            return CinemaTheme.amber
        }
        return style.textColor
    }

    var body: some View {
        if !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(spacing: 5) {
                if shouldShowDual {
                    Text(originalText)
                        .font(.system(size: max(12, style.fontSize * 0.62), weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.76))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 1)
                }

                styledSubtitleText
                    .id(translatedText)
                    .transition(style.enableFadeTransitions ? .opacity : .identity)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(backgroundLayer)
            .animation(style.enableFadeTransitions ? .easeInOut(duration: 0.2) : nil, value: translatedText)
            .onTapGesture {
                if let onWordTap {
                    let sourceSentence = shouldShowDual ? originalText : translatedText
                    let firstCandidate = sourceSentence
                        .split(separator: " ")
                        .map(String.init)
                        .first(where: { $0.count >= 4 }) ?? sourceSentence
                    onWordTap(firstCandidate, sourceSentence)
                }
            }
        }
    }

    @ViewBuilder
    private var styledSubtitleText: some View {
        let baseFont = Font.system(size: style.fontSize, weight: style.fontWeight.swiftUIWeight)

        if style.backgroundStyle == .outlinedText {
            ZStack {
                ForEach(Array(outlineOffsets.enumerated()), id: \.offset) { _, offset in
                    Text(translatedText)
                        .font(baseFont)
                        .foregroundStyle(Color.black)
                        .multilineTextAlignment(.center)
                        .lineLimit(style.maxVisibleLines)
                        .offset(x: offset.width, y: offset.height)
                }
                Text(translatedText)
                    .font(baseFont)
                    .foregroundStyle(effectiveTextColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(style.maxVisibleLines)
            }
        } else {
            Text(translatedText)
                .font(baseFont)
                .foregroundStyle(effectiveTextColor)
                .multilineTextAlignment(.center)
                .lineLimit(style.maxVisibleLines)
                .shadow(
                    color: .black.opacity(style.backgroundStyle == .transparent ? 0.95 : 0.65),
                    radius: style.backgroundStyle == .transparent ? 5 : 2,
                    x: 0,
                    y: 1.5
                )
        }
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        switch style.backgroundStyle {
        case .transparent, .outlinedText:
            Color.clear
        case .translucentBox:
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        case .classicCinema:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(CinemaTheme.amber.opacity(0.3), lineWidth: 0.8)
                )
        }
    }

    private var horizontalPadding: CGFloat {
        switch style.backgroundStyle {
        case .transparent, .outlinedText: return 8
        case .translucentBox: return 14
        case .classicCinema: return 16
        }
    }

    private var verticalPadding: CGFloat {
        switch style.backgroundStyle {
        case .transparent, .outlinedText: return 4
        case .translucentBox: return 9
        case .classicCinema: return 10
        }
    }

    private var outlineOffsets: [CGSize] {
        [
            CGSize(width: -1.4, height: -1.4),
            CGSize(width: 1.4, height: -1.4),
            CGSize(width: -1.4, height: 1.4),
            CGSize(width: 1.4, height: 1.4),
            CGSize(width: 0, height: 1.6),
            CGSize(width: 0, height: -1.6)
        ]
    }
}
