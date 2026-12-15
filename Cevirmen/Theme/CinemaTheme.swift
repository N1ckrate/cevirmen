import SwiftUI

enum CinemaTheme {
    static let background = Color(hex: 0x0B0D12)
    static let surface = Color(hex: 0x131722)
    static let surfaceElevated = Color(hex: 0x1B2233)
    static let border = Color.white.opacity(0.08)
    static let teal = Color(hex: 0x2DD4BF)
    static let amber = Color(hex: 0xFBBF24)
    static let coral = Color(hex: 0xFB7185)
    static let textPrimary = Color(hex: 0xF4F7FC)
    static let textSecondary = Color(hex: 0x94A3B8)
    static let textMuted = Color(hex: 0x64748B)

    static let heroGradient = LinearGradient(
        colors: [
            Color(hex: 0x2DD4BF),
            Color(hex: 0x14B8A6)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let warmGradient = LinearGradient(
        colors: [
            Color(hex: 0xFBBF24),
            Color(hex: 0xF59E0B)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cinemaBackdrop = LinearGradient(
        colors: [
            Color(hex: 0x0B0D12),
            Color(hex: 0x0F1522),
            Color(hex: 0x0B0D12)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(hexString: String, alpha: Double = 1.0) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct CinemaCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var strokeColor: Color = CinemaTheme.border

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(CinemaTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(strokeColor, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func cinemaCard(cornerRadius: CGFloat = 18, strokeColor: Color = CinemaTheme.border) -> some View {
        modifier(CinemaCardModifier(cornerRadius: cornerRadius, strokeColor: strokeColor))
    }
}
