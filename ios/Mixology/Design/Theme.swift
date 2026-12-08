import SwiftUI

/// Colours, type and shapes taken from the Mixology reference HUD.
enum Theme {
    static let bg = Color(hex: 0x0D0F17)
    static let panel = Color(hex: 0x1B1F2E)
    static let panelRaised = Color(hex: 0x262B3D)
    static let chip = Color(hex: 0x2C3145)
    static let stroke = Color.white.opacity(0.08)
    static let lime = Color(hex: 0xC4EE4A)
    static let cyan = Color(hex: 0x2FB0EE)
    static let lavender = Color(hex: 0xA79BF2)
    static let pink = Color(hex: 0xF2457E)
    static let amber = Color(hex: 0xF5B53F)
    static let text = Color.white
    static let textDim = Color(hex: 0x9AA1B6)
    static let textFaint = Color(hex: 0x6B7187)

    static let radius: CGFloat = 6
    static let sheetRadius: CGFloat = 16

    static func tint(_ t: Tint) -> Color {
        switch t {
        case .lime: return lime
        case .lavender: return lavender
        case .cyan: return cyan
        case .pink: return pink
        case .amber: return amber
        }
    }

    static func scoreColor(_ s: Int) -> Color {
        switch s {
        case 90...: return lime
        case 75..<90: return cyan
        case 60..<75: return amber
        default: return pink
        }
    }
}

extension Font {
    /// Heavy condensed display face used for titles and big numbers.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.compressed) }
    static func displayBold(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).width(.condensed) }
    static func label(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .medium) }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}
