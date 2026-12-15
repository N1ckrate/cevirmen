import SwiftUI

/// Compact cinema-grade Live Telemetry HUD showing real-time audio waveform bars,
/// detected source -> target language pill, active engine badge, and latency in milliseconds.
struct LiveHUDCard: View {
    let waveformBars: [Float]
    let detectedLanguage: String
    let targetLanguage: String
    let engineLabel: String
    let latencyMs: Int
    let isActive: Bool
    let isOnline: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isActive ? CinemaTheme.teal : CinemaTheme.textMuted)
                        .frame(width: 8, height: 8)
                        .shadow(color: isActive ? CinemaTheme.teal.opacity(0.8) : .clear, radius: 4)
                    Text(isActive ? "CANLI" : "HAZIR")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isActive ? CinemaTheme.teal : CinemaTheme.textSecondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background((isActive ? CinemaTheme.teal : Color.white).opacity(0.1), in: Capsule())

                // Detected -> Target Language Badge
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.caption2)
                        .foregroundStyle(CinemaTheme.amber)
                    Text("\(detectedLanguage) → \(targetLanguage)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(CinemaTheme.textPrimary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(CinemaTheme.surfaceElevated, in: Capsule())

                Spacer()

                // Active Engine Badge
                HStack(spacing: 4) {
                    Image(systemName: isOnline ? "sparkles" : "wifi.slash")
                        .font(.caption2)
                        .foregroundStyle(isOnline ? CinemaTheme.teal : CinemaTheme.amber)
                    Text(engineLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(CinemaTheme.textPrimary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(CinemaTheme.surfaceElevated, in: Capsule())

                // Latency Milliseconds Meter
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(latencyColor)
                    Text(latencyMs > 0 ? "\(latencyMs) ms" : "— ms")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(latencyColor)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(latencyColor.opacity(0.12), in: Capsule())
            }

            // Live Audio Level Waveform Visualizer
            HStack(alignment: .center, spacing: 4) {
                ForEach(Array(waveformBars.enumerated()), id: \.offset) { index, level in
                    let ratio = CGFloat(index) / CGFloat(max(1, waveformBars.count - 1))
                    let barHeight = max(5, CGFloat(level) * 34)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(
                            isActive
                                ? (ratio < 0.65 ? CinemaTheme.teal : CinemaTheme.amber)
                                : CinemaTheme.textMuted.opacity(0.35)
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: barHeight)
                        .animation(.easeOut(duration: 0.08), value: level)
                }
            }
            .frame(height: 36)
            .padding(.horizontal, 4)
        }
        .padding(14)
        .cinemaCard(
            cornerRadius: 18,
            strokeColor: isActive ? CinemaTheme.teal.opacity(0.35) : CinemaTheme.border
        )
    }

    private var latencyColor: Color {
        guard latencyMs > 0 else { return CinemaTheme.textSecondary }
        if latencyMs < 550 { return CinemaTheme.teal }
        if latencyMs < 1300 { return CinemaTheme.amber }
        return CinemaTheme.coral
    }
}
