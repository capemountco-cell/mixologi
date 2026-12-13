import SwiftUI

/// The bottom tab bar: icons only, sitting straight on the app's black, with a gold dot under the
/// selected tab. A tapped icon warms up with a soft glow for about a second and a half, then fades.
struct IconTabBar: View {
    var tabs: [AppTab]
    @Binding var selection: AppTab
    var badges: [AppTab: Int] = [:]

    @State private var glowing: AppTab?
    @State private var glowTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 64

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button { press(tab) } label: { item(tab) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(badges[tab].map { "\(tab.title), \($0) new" } ?? tab.title)
                    .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(Theme.bg.ignoresSafeArea(edges: .bottom))
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func item(_ tab: AppTab) -> some View {
        let on = selection == tab
        let lit = glowing == tab
        return VStack(spacing: 5) {
            ZStack {
                // Faint halo behind the icon while it glows.
                Circle()
                    .fill(RadialGradient(colors: [Theme.gold.opacity(0.16), Theme.gold.opacity(0.06), .clear],
                                         center: .center, startRadius: 0, endRadius: 30))
                    .frame(width: 60, height: 60)
                    .opacity(lit ? 1 : 0)
                TabIcon(tab: tab, filled: on)
                    .foregroundStyle(lit ? Color(hex: 0xE6D1A0) : on ? Theme.gold : Theme.textDim)
                    .shadow(color: Theme.gold.opacity(lit ? 0.55 : 0), radius: 5)
                    .frame(width: 26, height: 26)
                    .overlay(alignment: .topTrailing) {
                        if let n = badges[tab], n > 0 {
                            Circle().fill(Theme.gold).frame(width: 8, height: 8).offset(x: 4, y: -2)
                        }
                    }
            }
            .frame(width: 56, height: 40)
            Circle().fill(on ? Theme.gold : .clear).frame(width: 4, height: 4)
        }
        .frame(height: 56)
        .contentShape(Rectangle())
    }

    private func press(_ tab: AppTab) {
        selection = tab
        glowTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) { glowing = tab }
        glowTask = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.7)) { glowing = nil }
        }
    }
}

/// Line icons drawn to match the rest of the app (thin strokes, rounded joins).
struct TabIcon: View {
    var tab: AppTab
    var filled: Bool

    var body: some View {
        ZStack {
            if filled, let f = fillShape { f.fill(Theme.gold.opacity(0.16)) }
            shape.stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    private var fillShape: Path? {
        switch tab {
        case .tonight: return Self.house
        default: return nil
        }
    }

    private var shape: Path {
        switch tab {
        case .tonight: return Self.house
        case .team: return Self.team
        case .book: return Self.book
        case .practice: return Self.shaker
        case .me: return Self.person
        }
    }

    // All paths are drawn on a 26 × 26 box (the 24-unit grid scaled by 26/24).
    static let k: CGFloat = 26.0 / 24.0
    static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

    static let house: Path = Path { p in
        p.move(to: TabIcon.pt(4, 10.5))
        p.addLine(to: TabIcon.pt(12, 4))
        p.addLine(to: TabIcon.pt(20, 10.5))
        p.addLine(to: TabIcon.pt(20, 20))
        p.addQuadCurve(to: TabIcon.pt(19, 21), control: TabIcon.pt(20, 21))
        p.addLine(to: TabIcon.pt(14.5, 21))
        p.addLine(to: TabIcon.pt(14.5, 15))
        p.addLine(to: TabIcon.pt(9.5, 15))
        p.addLine(to: TabIcon.pt(9.5, 21))
        p.addLine(to: TabIcon.pt(5, 21))
        p.addQuadCurve(to: TabIcon.pt(4, 20), control: TabIcon.pt(4, 21))
        p.closeSubpath()
    }

    static let team: Path = Path { p in
        p.addEllipse(in: CGRect(origin: TabIcon.pt(5.5, 4), size: CGSize(width: 7 * TabIcon.k, height: 7 * TabIcon.k)))
        p.move(to: TabIcon.pt(2.5, 20))
        p.addCurve(to: TabIcon.pt(15.5, 20), control1: TabIcon.pt(3.1, 16.6), control2: TabIcon.pt(14.9, 16.6))
        p.move(to: TabIcon.pt(16, 4.3))
        p.addQuadCurve(to: TabIcon.pt(16, 10.7), control: TabIcon.pt(20.5, 7.5))
        p.move(to: TabIcon.pt(18, 14.8))
        p.addQuadCurve(to: TabIcon.pt(21.5, 20), control: TabIcon.pt(21, 16))
    }

    static let book: Path = Path { p in
        p.move(to: TabIcon.pt(5, 19.5))
        p.addLine(to: TabIcon.pt(5, 4.5))
        p.addQuadCurve(to: TabIcon.pt(6.5, 3), control: TabIcon.pt(5, 3))
        p.addLine(to: TabIcon.pt(19, 3))
        p.addLine(to: TabIcon.pt(19, 18))
        p.addLine(to: TabIcon.pt(6.5, 18))
        p.addQuadCurve(to: TabIcon.pt(5, 19.5), control: TabIcon.pt(5, 18))
        p.addQuadCurve(to: TabIcon.pt(6.5, 21), control: TabIcon.pt(5, 21))
        p.addLine(to: TabIcon.pt(19, 21))
    }

    static let shaker: Path = Path { p in
        p.move(to: TabIcon.pt(8, 8))
        p.addLine(to: TabIcon.pt(16, 8))
        p.addLine(to: TabIcon.pt(14.8, 20.2))
        p.addQuadCurve(to: TabIcon.pt(13.8, 21), control: TabIcon.pt(14.7, 21))
        p.addLine(to: TabIcon.pt(10.2, 21))
        p.addQuadCurve(to: TabIcon.pt(9.2, 20.2), control: TabIcon.pt(9.3, 21))
        p.closeSubpath()
        p.move(to: TabIcon.pt(9, 8))
        p.addLine(to: TabIcon.pt(9, 6.5))
        p.addQuadCurve(to: TabIcon.pt(10.5, 5), control: TabIcon.pt(9, 5))
        p.addLine(to: TabIcon.pt(13.5, 5))
        p.addQuadCurve(to: TabIcon.pt(15, 6.5), control: TabIcon.pt(15, 5))
        p.addLine(to: TabIcon.pt(15, 8))
        p.move(to: TabIcon.pt(11, 5))
        p.addLine(to: TabIcon.pt(11, 3))
        p.addLine(to: TabIcon.pt(13, 3))
        p.addLine(to: TabIcon.pt(13, 5))
    }

    static let person: Path = Path { p in
        p.addEllipse(in: CGRect(origin: TabIcon.pt(8, 4), size: CGSize(width: 8 * TabIcon.k, height: 8 * TabIcon.k)))
        p.move(to: TabIcon.pt(4, 21))
        p.addCurve(to: TabIcon.pt(20, 21), control1: TabIcon.pt(4.8, 17), control2: TabIcon.pt(19.2, 17))
    }
}
