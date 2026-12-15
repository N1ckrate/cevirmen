import ReplayKit
import SwiftUI
import UIKit

/// Embeds Apple's `RPSystemBroadcastPickerView` pre-targeted directly to Çevirmen's
/// `CevirmenBroadcastExtension` while presenting a cinema-styled one-tap Turkish CTA button.
struct BroadcastStartButton: View {
    let isActive: Bool
    var onStopTap: () -> Void
    @State private var pickerTrigger = BroadcastPickerTrigger()

    var body: some View {
        ZStack {
            HiddenBroadcastPickerView(trigger: pickerTrigger)
                .frame(width: 1, height: 1)
                .opacity(0.01)

            Button {
                if isActive {
                    onStopTap()
                } else {
                    pickerTrigger.openPicker()
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isActive ? Color.white.opacity(0.2) : Color.black.opacity(0.22))
                            .frame(width: 40, height: 40)
                        Image(systemName: isActive ? "stop.fill" : "dot.radiowaves.left.and.right")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(isActive ? Color.white : CinemaTheme.background)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isActive ? "Canlı Çeviriyi Durdur" : "Canlı Çeviriyi Başlat")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(isActive ? Color.white : CinemaTheme.background)
                        Text(isActive ? "YouTube, Safari ve tüm uygulamalardan ses yakalanıyor" : "YouTube, Safari, Twitch, Kick veya Netflix üzerinde çalışır")
                            .font(.caption)
                            .foregroundStyle(isActive ? Color.white.opacity(0.85) : CinemaTheme.background.opacity(0.82))
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: isActive ? "waveform" : "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(isActive ? Color.white : CinemaTheme.background)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            isActive
                                ? LinearGradient(colors: [CinemaTheme.coral, Color(hex: 0xE11D48)], startPoint: .leading, endPoint: .trailing)
                                : CinemaTheme.heroGradient
                        )
                        .shadow(color: (isActive ? CinemaTheme.coral : CinemaTheme.teal).opacity(0.35), radius: 16, y: 6)
                )
            }
            .buttonStyle(.plain)
        }
    }
}

final class BroadcastPickerTrigger {
    weak var pickerView: RPSystemBroadcastPickerView?

    func openPicker() {
        guard let pickerView else { return }
        for subview in pickerView.subviews {
            if let button = subview as? UIButton {
                button.sendActions(for: .allTouchEvents)
                return
            }
        }
    }
}

private struct HiddenBroadcastPickerView: UIViewRepresentable {
    let trigger: BroadcastPickerTrigger

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        picker.preferredExtension = AppGroupConfig.broadcastExtensionBundleID
        picker.showsMicrophoneButton = false
        trigger.pickerView = picker
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = AppGroupConfig.broadcastExtensionBundleID
        trigger.pickerView = uiView
    }
}
