import SwiftUI

/// The bottom tab bar: icons only, sitting straight on the app's black. The selected tab sits on a
/// soft gold pill that springs in when tapped, and the icon squashes, pops and settles, then does
/// its own small move: Tonight's roof lifts, Team's second person hops, the House Book tips, the
/// shaker's cap lifts as the tin shakes, and Me's head bobs. Reduce Motion keeps only a fade.
struct IconTabBar: View {
    var tabs: [AppTab]
    @Binding var selection: AppTab
    var badges: [AppTab: Int] = [:]

    /// Bumped on every tap, so the bounce plays again even on the tab that's already selected.
    @State private var taps: [AppTab: Int] = [:]
    @State private var tapCount = 0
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
        .sensoryFeedback(.selection, trigger: tapCount)
    }

    private func item(_ tab: AppTab) -> some View {
        let on = selection == tab
        return ZStack {
            Capsule()
                .fill(Theme.gold.opacity(0.14))
                .overlay(Capsule().stroke(Theme.gold.opacity(0.22), lineWidth: 1))
                .frame(width: 64, height: 40)
                .scaleEffect(on || reduceMotion ? 1 : 0.6)
                .opacity(on ? 1 : 0)
                .animation(on ? (reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.55))
                              : .easeOut(duration: 0.16), value: on)

            BouncingTabIcon(tab: tab, filled: on, trigger: taps[tab, default: 0], still: reduceMotion)
                .foregroundStyle(on ? Theme.gold : Theme.textDim)
                .animation(.easeOut(duration: 0.15), value: on)
                .frame(width: 26, height: 26)
                .overlay(alignment: .topTrailing) {
                    if let n = badges[tab], n > 0 {
                        Circle().fill(Theme.gold).frame(width: 8, height: 8).offset(x: 4, y: -2)
                    }
                }
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .contentShape(Rectangle())
    }

    private func press(_ tab: AppTab) {
        selection = tab
        tapCount += 1
        taps[tab, default: 0] += 1
    }
}

/// One tab icon and its bounce. All tabs share the squash and pop; the amounts below give each its own move.
private struct BouncingTabIcon: View {
    var tab: AppTab
    var filled: Bool
    var trigger: Int
    var still: Bool

    struct Motion {
        var sx: CGFloat = 1
        var sy: CGFloat = 1
        var y: CGFloat = 0
        /// How far the moving part (roof, second person, cap, head) is raised.
        var lift: CGFloat = 0
        /// Rotation of the whole icon about its base, in degrees (the book's tip, the shaker's shake).
        var tilt: Double = 0
    }

    /// Lift in points and the delay before it starts.
    private var lift: (amount: CGFloat, delay: Double) {
        switch tab {
        case .tonight, .me: return (4, 0)
        case .team: return (3.5, 0.06)
        case .practice: return (4, 0)
        case .book: return (0, 0)
        }
    }

    /// The swings of the rotation, in degrees: the book tips once, the shaker shakes.
    private var swings: [Double] {
        switch tab {
        case .book: return [-14, 4, 0, 0]
        case .practice: return [-11, 9, -6, 3]
        default: return [0, 0, 0, 0]
        }
    }

    var body: some View {
        if still {
            TabIcon(tab: tab, filled: filled)
        } else {
            let l = lift, s = swings
            KeyframeAnimator(initialValue: Motion(), trigger: trigger) { m in
                TabIcon(tab: tab, filled: filled, lift: m.lift)
                    .rotationEffect(.degrees(m.tilt), anchor: .bottom)
                    .scaleEffect(x: m.sx, y: m.sy, anchor: .bottom)
                    .offset(y: m.y)
            } keyframes: { _ in
                KeyframeTrack(\.sx) {
                    CubicKeyframe(1.14, duration: 0.10)
                    CubicKeyframe(0.93, duration: 0.13)
                    CubicKeyframe(1.03, duration: 0.11)
                    CubicKeyframe(1, duration: 0.12)
                }
                KeyframeTrack(\.sy) {
                    CubicKeyframe(0.82, duration: 0.10)
                    CubicKeyframe(1.10, duration: 0.13)
                    CubicKeyframe(0.97, duration: 0.11)
                    CubicKeyframe(1, duration: 0.12)
                }
                KeyframeTrack(\.y) {
                    CubicKeyframe(0, duration: 0.10)
                    CubicKeyframe(-5, duration: 0.13)
                    CubicKeyframe(0, duration: 0.11)
                    CubicKeyframe(0, duration: 0.12)
                }
                KeyframeTrack(\.lift) {
                    LinearKeyframe(0, duration: 0.12 + l.delay)
                    CubicKeyframe(l.amount, duration: 0.17)
                    CubicKeyframe(-l.amount * 0.15, duration: 0.14)
                    CubicKeyframe(0, duration: 0.13)
                }
                KeyframeTrack(\.tilt) {
                    LinearKeyframe(0, duration: 0.14)
                    CubicKeyframe(s[0], duration: 0.09)
                    CubicKeyframe(s[1], duration: 0.09)
                    CubicKeyframe(s[2], duration: 0.09)
                    CubicKeyframe(s[3], duration: 0.09)
                    CubicKeyframe(0, duration: 0.12)
                }
            }
        }
    }
}

/// Line icons drawn to match the rest of the app (thin strokes, rounded joins). Each is split into a
/// still part and a moving part, which `lift` raises.
struct TabIcon: View {
    var tab: AppTab
    var filled: Bool
    var lift: CGFloat = 0

    private let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

    var body: some View {
        ZStack {
            if filled, let f = fillShape { f.fill(Theme.gold.opacity(0.16)) }
            base.stroke(style: style)
            moving.stroke(style: style).offset(y: -lift)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    private var fillShape: Path? {
        tab == .tonight ? Self.houseWalls : nil
    }

    private var base: Path {
        switch tab {
        case .tonight: return Self.houseWalls
        case .team: return Self.teamFront
        case .book: return Self.book
        case .practice: return Self.shakerTin
        case .me: return Self.shoulders
        }
    }

    private var moving: Path {
        switch tab {
        case .tonight: return Self.roof
        case .team: return Self.teamBack
        case .book: return Path()
        case .practice: return Self.shakerCap
        case .me: return Self.head
        }
    }

    // All paths are drawn on a 26 × 26 box (the 24-unit grid scaled by 26/24).
    static let k: CGFloat = 26.0 / 24.0
    static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

    static let houseWalls: Path = Path { p in
        p.move(to: TabIcon.pt(5.5, 11.5))
        p.addLine(to: TabIcon.pt(5.5, 20))
        p.addQuadCurve(to: TabIcon.pt(6.5, 21), control: TabIcon.pt(5.5, 21))
        p.addLine(to: TabIcon.pt(9.5, 21))
        p.addLine(to: TabIcon.pt(9.5, 15))
        p.addLine(to: TabIcon.pt(14.5, 15))
        p.addLine(to: TabIcon.pt(14.5, 21))
        p.addLine(to: TabIcon.pt(17.5, 21))
        p.addQuadCurve(to: TabIcon.pt(18.5, 20), control: TabIcon.pt(18.5, 21))
        p.addLine(to: TabIcon.pt(18.5, 11.5))
    }

    static let roof: Path = Path { p in
        p.move(to: TabIcon.pt(3.5, 11.5))
        p.addLine(to: TabIcon.pt(12, 4.5))
        p.addLine(to: TabIcon.pt(20.5, 11.5))
    }

    static let teamFront: Path = Path { p in
        p.addEllipse(in: CGRect(origin: TabIcon.pt(5.5, 4), size: CGSize(width: 7 * TabIcon.k, height: 7 * TabIcon.k)))
        p.move(to: TabIcon.pt(2.5, 20))
        p.addCurve(to: TabIcon.pt(15.5, 20), control1: TabIcon.pt(3.1, 16.6), control2: TabIcon.pt(14.9, 16.6))
    }

    static let teamBack: Path = Path { p in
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
        p.move(to: TabIcon.pt(9, 7.5))
        p.addLine(to: TabIcon.pt(15, 7.5))
    }

    static let shakerTin: Path = Path { p in
        p.move(to: TabIcon.pt(8, 8))
        p.addLine(to: TabIcon.pt(16, 8))
        p.addLine(to: TabIcon.pt(14.8, 20.2))
        p.addQuadCurve(to: TabIcon.pt(13.8, 21), control: TabIcon.pt(14.7, 21))
        p.addLine(to: TabIcon.pt(10.2, 21))
        p.addQuadCurve(to: TabIcon.pt(9.2, 20.2), control: TabIcon.pt(9.3, 21))
        p.closeSubpath()
    }

    static let shakerCap: Path = Path { p in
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

    static let shoulders: Path = Path { p in
        p.move(to: TabIcon.pt(4, 21))
        p.addCurve(to: TabIcon.pt(20, 21), control1: TabIcon.pt(4.8, 17), control2: TabIcon.pt(19.2, 17))
    }

    static let head: Path = Path { p in
        p.addEllipse(in: CGRect(origin: TabIcon.pt(8, 4), size: CGSize(width: 8 * TabIcon.k, height: 8 * TabIcon.k)))
    }
}
