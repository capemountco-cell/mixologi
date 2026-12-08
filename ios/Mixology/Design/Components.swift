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
                    Image(systemName: done ? "checkmark.circle.fill" : "hand.tap").font(.system(size: 20, weight: .light))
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
            .background(Capsule().fill(.ultraThinMaterial))
            .background(Capsule().fill(LinearGradient(colors: [Theme.gold.opacity(0.22), Theme.gold.opacity(0.06)],
                                                      startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.5), lineWidth: 1))
            .shadow(color: Theme.gold.opacity(0.18), radius: 18)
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
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.ultraThinMaterial))
                .overlay(Circle().stroke(Theme.stroke))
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
