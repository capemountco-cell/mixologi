import SwiftUI

/// Section header with the short gold underline from the reference ("Live", "Attempt 3 checks").
struct SectionHeader: View {
    var title: String
    var trailing: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).capsLabel(Theme.text)
                Spacer()
                Text(trailing).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.textDim)
            }
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.stroke).frame(height: 1)
                Rectangle().fill(Theme.gold).frame(width: 28, height: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Numbered gold badge used on the body and in the live list.
struct NumberBadge: View {
    var n: Int
    var size: CGFloat = 22
    var body: some View {
        Text("\(n)")
            .font(.system(size: size * 0.56, weight: .regular, design: .serif))
            .foregroundStyle(Theme.gold)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.black.opacity(0.55)))
            .overlay(Circle().stroke(Theme.gold.opacity(0.7), lineWidth: 1))
    }
}

/// Phase chips: ready | tip | pour | cut.
struct PhaseTabs: View {
    var phases: [String]
    var active: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(phases.enumerated()), id: \.offset) { i, p in
                Text(p)
                    .capsLabel(i == active ? Color.black : Theme.text.opacity(0.85), size: 11)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(Capsule().fill(i == active ? Theme.cyan : Theme.chip))
            }
        }
        .animation(.easeOut(duration: 0.12), value: active)
        .accessibilityLabel("Phase: \(phases.indices.contains(active) ? phases[active] : "")")
    }
}

/// Small score card per attempt or recipe step, with the coloured check strip underneath.
struct RepCard: View {
    var label: String
    var score: Int?
    var checks: [CheckResult] = []
    var tints: [String: Tint] = [:]
    var selected = false
    var done = false
    var measured = true
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.textDim).lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if measured {
                    Text(score.map(String.init) ?? "–").font(.display(34)).foregroundStyle(Theme.text)
                        .contentTransition(.numericText())
                } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "hand.tap").font(.brand(20, .light))
                        .foregroundStyle(done ? Theme.lime : Theme.textDim).frame(height: 40)
                }
            }
            HStack(spacing: 2) {
                if checks.isEmpty {
                    ForEach(0..<6, id: \.self) { _ in Capsule().fill(done && measured ? Theme.textFaint : Theme.chip).frame(height: 3) }
                } else {
                    ForEach(checks) { c in
                        Capsule().fill(c.passed ? Theme.tint(tints[c.id] ?? .lime) : Theme.pink).frame(height: 3)
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: 118)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThinMaterial))
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panelRaised))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? Theme.gold : Theme.stroke, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(measured ? "\(label), score \(score.map(String.init) ?? (done ? "skipped" : "pending"))" : "\(label), \(done ? "done" : "to do")")
    }
}

struct PrimaryButton: View {
    var title: String
    var symbol: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 15, weight: .light)) }
                Text(title).font(.caps(13)).tracking(3).textCase(.uppercase)
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 54)
            .frame(minHeight: 60)
            .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x15171A), Color(hex: 0x0A0B0C)],
                                                      startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.34), lineWidth: 1))
            .overlay(Capsule().inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.09), .clear],
                                                                   startPoint: .top, endPoint: .center), lineWidth: 1))
            .shadow(color: .black.opacity(0.7), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
    }
}

struct IconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.gold)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.black.opacity(0.45)))
                .background(Circle().fill(.ultraThinMaterial).opacity(0.5))
                .overlay(Circle().stroke(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(Theme.radius + 6)
    }
}

/// Ring used for scores and level progress.
struct ScoreRing: View {
    var progress: Double
    var color: Color = Theme.lime
    var lineWidth: CGFloat = 4
    var body: some View {
        ZStack {
            Circle().stroke(Theme.chip, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct StatTile: View {
    var label: String
    var value: String
    var tint: Color = Theme.text
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).capsLabel(Theme.textDim, size: 10)
            Text(value).font(.display(30)).foregroundStyle(tint).minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The Mixology serif wordmark (template image, tinted white by default).
struct Wordmark: View {
    var width: CGFloat
    var color: Color = .white
    var body: some View {
        Image("Wordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .foregroundStyle(color)
            .accessibilityLabel("Mixology")
    }
}

/// Wraps a screen in its own NavigationStack only when it isn't already inside one
/// (pushed screens keep the bottom tab bar; sheets cover it).
struct MaybeStack<Content: View>: View {
    var embedded: Bool
    @ViewBuilder var content: Content

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }
}

/// Round 44 pt header button: dark chip, hairline edge, gold icon. Used on both sides of every screen's top bar.
struct RoundIconButton: View {
    var symbol: String
    var label: String
    var onPhoto = false
    var action: () -> Void
    var body: some View {
        Button(action: action) { RoundIcon(symbol: symbol, onPhoto: onPhoto) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}

/// The look of a round header button, for NavigationLinks that need it.
struct RoundIcon: View {
    var symbol: String
    /// Over a photo the chip goes darker so the gold icon still reads.
    var onPhoto = false
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Theme.gold)
            .frame(width: 44, height: 44)
            .background(Circle().fill(onPhoto ? Color.black.opacity(0.6) : Theme.chip))
            .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
            .contentShape(Circle())
    }
}

/// The one header every screen shares: a 44 pt bar with a small centred title in tracked caps
/// and room for a round button on each side. Tab screens draw it at the top of their content.
struct ScreenHeader<Leading: View, Trailing: View>: View {
    var title: String
    /// A small gold line set tight under the title; the pair stays centred between the buttons.
    var subtitle: String? = nil
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    var body: some View {
        ZStack {
            VStack(spacing: 3) {
                HeaderTitle(title: title)
                if let subtitle {
                    Text(subtitle).font(.caps(10)).tracking(2.4).textCase(.uppercase)
                        .foregroundStyle(Theme.gold)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 56)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                leading
                Spacer(minLength: 0)
                trailing
            }
        }
        // Always the full width, so the title is centred on the screen even with no buttons beside it.
        .frame(maxWidth: .infinity)
        .frame(height: 44)
    }
}

extension ScreenHeader where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title; self.subtitle = subtitle; self.leading = EmptyView(); self.trailing = trailing()
    }
}

extension ScreenHeader where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title; self.subtitle = subtitle; self.leading = EmptyView(); self.trailing = EmptyView()
    }
}

struct HeaderTitle: View {
    var title: String
    var body: some View {
        Text(title)
            .font(.brand(13, .medium)).tracking(3).textCase(.uppercase)
            .foregroundStyle(Theme.text)
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Pushed screens: the same small centred title in the navigation bar, and a round gold back button.
private struct ScreenTitleModifier: ViewModifier {
    var title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(isPresented)
            .toolbar {
                ToolbarItem(placement: .principal) { HeaderTitle(title: title) }
                if isPresented {
                    ToolbarItem(placement: .topBarLeading) {
                        RoundIconButton(symbol: "chevron.left", label: "Back") { dismiss() }
                    }
                }
            }
    }
}

extension View {
    /// Small centred screen title in the top bar: Montserrat, tracked caps, with a round gold back button when pushed.
    func screenTitle(_ title: String) -> some View { modifier(ScreenTitleModifier(title: title)) }

    /// The same, only when this screen was pushed; tab and sheet roots draw a ScreenHeader instead.
    @ViewBuilder func screenTitle(_ title: String, when on: Bool) -> some View {
        if on { screenTitle(title) } else { self }
    }
}

/// Keep the edge swipe back working on screens that swap the system back button for the round one.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

/// Gold caps section label with a quiet count on the right (no rule), as on Challenges and Progress.
struct GoldHeader: View {
    var title: String
    var trailing: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).capsLabel(Theme.gold)
            Spacer()
            Text(trailing).font(.system(size: 13)).foregroundStyle(Theme.textFaint)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Thin rounded progress bar: gold on a faint track.
struct GoldBar: View {
    var progress: Double
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.chip)
                Capsule().fill(Theme.gold).frame(width: g.size.width * max(0, min(1, progress)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Number-first tile: big Montserrat value over a small label.
struct NumberTile: View {
    var value: String
    var label: String
    var tint: Color = Theme.text
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.display(26)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.textDim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(Theme.radius)
        .accessibilityElement(children: .combine)
    }
}

/// A dark fade under the status bar, so pages scrolling up don't show through the clock and battery.
struct StatusBarScrim: View {
    var body: some View {
        GeometryReader { g in
            let top = g.safeAreaInsets.top
            LinearGradient(stops: [.init(color: Theme.bg, location: 0),
                                   .init(color: Theme.bg.opacity(0.85), location: top / (top + 10)),
                                   .init(color: Theme.bg.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: top + 10)
                .offset(y: -top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
