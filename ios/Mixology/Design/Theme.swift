import SwiftUI

/// Noir: near-pure black with a barely-there gradient, smoked glass and a restrained gold accent.
/// Token names are kept from the first palette so every screen picks the new look up.
enum Theme {
    static let bg = Color(hex: 0x030303)
    /// Top of the background gradient: a soft graphite that fades into black.
    static let bgWarm = Color(hex: 0x141414)
    /// Glass fills: translucent white over the black gradient.
    static let panel = Color.white.opacity(0.045)
    static let panelRaised = Color.white.opacity(0.075)
    static let chip = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.10)
    /// Smoked glass for panels drawn over the live camera.
    static let hud = Color(hex: 0x0A0A0A, alpha: 0.66)

    /// Accents (legacy names). `lime` is now the champagne gold used for every primary accent.
    static let lime = Color(hex: 0xD9BE86)
    static let gold = lime
    static let cyan = Color(hex: 0xF0DDB3)   // pale champagne, secondary highlight
    static let lavender = Color(hex: 0xBFB3CF) // muted mauve
    static let pink = Color(hex: 0xC97A62)   // terracotta for misses
    static let amber = Color(hex: 0xB8975A)  // bronze

    static let text = Color(hex: 0xF4F1EA)
    static let textDim = Color(hex: 0xB9B3A8)
    static let textFaint = Color(hex: 0x857F74)

    static let radius: CGFloat = 16
    static let sheetRadius: CGFloat = 28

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

/// Black with a slight graphite-to-black gradient and the faintest warm glow at the top.
struct LuxeBackground: View {
    var body: some View {
        ZStack {
            Color.black
            LinearGradient(stops: [.init(color: Theme.bgWarm, location: 0),
                                   .init(color: Theme.bg, location: 0.55),
                                   .init(color: .black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.gold.opacity(0.05), .clear], center: UnitPoint(x: 0.5, y: 0),
                           startRadius: 0, endRadius: 360)
        }
        .ignoresSafeArea()
    }
}

extension Font {
    /// Thin, airy display face for titles and big numbers.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .thin) }
    static func displayBold(_ size: CGFloat) -> Font { .system(size: size, weight: .light) }
    static func label(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .regular) }
    /// Small letter-spaced caps label (pair with `.tracking(2.4)` and uppercase text).
    static func caps(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .medium) }
}

extension View {
    /// Small caps label in the luxe style.
    func capsLabel(_ color: Color = Theme.textDim, size: CGFloat = 11) -> some View {
        self.font(.caps(size)).tracking(size * 0.24).textCase(.uppercase).foregroundStyle(color)
    }

    /// Frosted glass surface.
    func glass(_ radius: CGFloat = Theme.radius) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial))
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}
