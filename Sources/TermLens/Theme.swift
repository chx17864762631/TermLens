import SwiftUI

enum TermLensTheme {
    static let ink = Color(hex: 0x202729)
    static let secondaryInk = Color(hex: 0x667174)
    static let canvas = Color(hex: 0xF7F9F8)
    static let panel = Color(hex: 0xFFFFFF)
    static let accent = Color(hex: 0x278C80)
    static let accentSoft = Color(hex: 0xDCEFEB)
    static let hairline = Color(hex: 0xDDE4E2)
    static let warning = Color(hex: 0xA36B28)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}
