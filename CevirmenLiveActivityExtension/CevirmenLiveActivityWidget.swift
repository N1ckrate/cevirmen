import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct CevirmenLiveActivityWidget: Widget {
    private let bgDark = Color(red: 0.043, green: 0.051, blue: 0.071)
    private let teal = Color(red: 0.176, green: 0.831, blue: 0.749)
    private let amber = Color(red: 0.984, green: 0.749, blue: 0.141)
    private let coral = Color(red: 0.984, green: 0.443, blue: 0.522)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TranslationActivityAttributes.self) { context in
            // Lock Screen / Banner Live Activity
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(context.state.isActive ? teal : Color.gray)
                        .frame(width: 8, height: 8)

                    Text("ÇEVİRMEN CANLI")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(teal)

                    Text("\(context.state.detectedLanguageCode) → \(context.state.targetLanguageCode)")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.1), in: Capsule())
                        .foregroundStyle(.white)

                    if context.state.latencyMs > 0 {
                        Text("\(context.state.latencyMs) ms")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(amber)
                    }

                    Spacer()

                    Button(intent: StopTranslationIntent()) {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                                .font(.caption2)
                            Text("Durdur")
                                .font(.caption2.weight(.bold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(coral.opacity(0.22), in: Capsule())
                        .foregroundStyle(coral)
                    }
                    .buttonStyle(.plain)
                }

                if context.state.showDualSubtitle,
                   !context.state.originalText.isEmpty,
                   context.state.originalText != context.state.translatedText {
                    Text(context.state.originalText)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.65))
                        .lineLimit(1)
                }

                Text(context.state.translatedText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Text(context.attributes.modeLabel)
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.5))
                    Spacer()
                    Text(context.state.engineLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(teal.opacity(0.9))
                }
            }
            .padding(14)
            .activityBackgroundTint(bgDark)
            .activitySystemActionForegroundColor(teal)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "captions.bubble.fill")
                            .foregroundStyle(teal)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Çevirmen")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            Text("\(context.state.detectedLanguageCode) → \(context.state.targetLanguageCode)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(amber)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: StopTranslationIntent()) {
                        Label("Durdur", systemImage: "stop.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(coral)
                    }
                    .buttonStyle(.plain)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if context.state.showDualSubtitle,
                           !context.state.originalText.isEmpty,
                           context.state.originalText != context.state.translatedText {
                            Text(context.state.originalText)
                                .font(.caption2)
                                .foregroundStyle(Color.white.opacity(0.62))
                                .lineLimit(1)
                        }

                        Text(context.state.translatedText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack {
                            Text(context.state.engineLabel)
                                .font(.caption2)
                                .foregroundStyle(teal)
                            Spacer()
                            if context.state.latencyMs > 0 {
                                Text("\(context.state.latencyMs) ms")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(amber)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "captions.bubble.fill")
                    .foregroundStyle(teal)
            } compactTrailing: {
                Text("\(context.state.detectedLanguageCode)→\(context.state.targetLanguageCode)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(amber)
            } minimal: {
                Image(systemName: "captions.bubble.fill")
                    .foregroundStyle(teal)
            }
            .keylineTint(teal)
        }
    }
}
