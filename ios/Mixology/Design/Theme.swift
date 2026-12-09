import SwiftUI

/// Noir: near-pure black with a barely-there gradient, smoked glass and a restrained gold accent.
/// Token names are kept from the first palette so every screen picks the new look up.
enum Theme {
    static let bg = Color(hex: 0x030303)
    /// Top of the background gradient: a soft graphite that fades into black.
    static let bgWarm = Color(hex: 0x0D0D11)
    /// Glass fills: translucent white over the black gradient.
    /// Cards: an almost-black, faintly warm solid with a hairline edge (no grey frost).
    static let panel = Color(hex: 0x0F0E0C)
    static let panelRaised = Color(hex: 0x16130E)
    static let chip = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.09)
    /// Smoked glass for panels drawn over the live camera.
    static let hud = Color(hex: 0x0A0A0A, alpha: 0.66)

    /// Accents (legacy names). `lime` is now the champagne gold used for every primary accent.
    static let lime = Color(hex: 0xD4BC86)
    static let gold = lime
    static let cyan = Color(hex: 0xF0DDB3)   // pale champagne, secondary highlight
    static let lavender = Color(hex: 0xBFB3CF) // muted mauve
    static let pink = Color(hex: 0xC97A62)   // terracotta for misses
    static let amber = Color(hex: 0xB8975A)  // bronze

    static let text = Color(hex: 0xF4F1EA)
    static let textDim = Color(hex: 0xA39E95)
    static let textFaint = Color(hex: 0x8E897F)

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

/// Pure black with only a faint cool lift at the very top, like a dark bar at night.
struct LuxeBackground: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.bgWarm, location: 0),
                               .init(color: Color(hex: 0x070708), location: 0.38),
                               .init(color: Theme.bg, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension Font {
    /// Montserrat, bundled under Resources/Fonts (SIL Open Font License). Used for titles, numbers and caps labels;
    /// smaller body text stays on the system face for legibility.
    static func brand(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .ultraLight, .thin, .light: name = "Montserrat-Light"
        case .medium: name = "Montserrat-Medium"
        case .semibold, .bold, .heavy, .black: name = "Montserrat-SemiBold"
        default: name = "Montserrat-Regular"
        }
        return .custom(name, fixedSize: size)
    }

    /// Light display face for titles and big numbers.
    static func display(_ size: CGFloat) -> Font { brand(size, .light) }
    static func displayBold(_ size: CGFloat) -> Font { brand(size, .regular) }
    static func label(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .regular) }
    /// Small letter-spaced caps label (pair with `.tracking(2.4)` and uppercase text).
    static func caps(_ size: CGFloat = 11) -> Font { brand(size, .semibold) }
}

extension View {
    /// Small caps label in the luxe style.
    func capsLabel(_ color: Color = Theme.textDim, size: CGFloat = 11) -> some View {
        self.font(.caps(size)).tracking(size * 0.24).textCase(.uppercase).foregroundStyle(color)
    }

    /// Card surface: near-black solid with a hairline edge.
    func glass(_ radius: CGFloat = Theme.radius) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}
