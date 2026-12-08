import SwiftUI

/// Section header with the short cyan underline from the reference ("Live", "Attempt 3 checks").
struct SectionHeader: View {
    var title: String
    var trailing: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text(trailing).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textDim)
            }
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.stroke).frame(height: 1)
                Rectangle().fill(Theme.cyan).frame(width: 40, height: 2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Numbered lime badge used on the body and in the live list.
struct NumberBadge: View {
    var n: Int
    var size: CGFloat = 22
    var body: some View {
        Text("\(n)")
            .font(.system(size: size * 0.62, weight: .heavy).width(.condensed))
            .foregroundStyle(Color.black)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.lime))
            .overlay(Circle().stroke(Color.black.opacity(0.8), lineWidth: 1.5))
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
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(i == active ? Color.black : Theme.text.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(RoundedRectangle(cornerRadius: 2).fill(i == active ? Theme.cyan : Theme.chip))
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
                Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textDim).lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if measured {
                    Text(score.map(String.init) ?? "–").font(.display(34)).foregroundStyle(Theme.text)
                        .contentTransition(.numericText())
                } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "hand.tap").font(.system(size: 20, weight: .bold))
                        .foregroundStyle(done ? Theme.lime : Theme.textDim).frame(height: 40)
                }
            }
            HStack(spacing: 2) {
                if checks.isEmpty {
                    ForEach(0..<6, id: \.self) { _ in Rectangle().fill(done && measured ? Theme.textFaint : Theme.chip).frame(height: 4) }
                } else {
                    ForEach(checks) { c in
                        Rectangle().fill(c.passed ? Theme.tint(tints[c.id] ?? .lime) : Theme.pink).frame(height: 4)
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(width: 118)
        .background(RoundedRectangle(cornerRadius: 2).fill(Theme.panelRaised.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(selected ? Theme.cyan : Theme.stroke, lineWidth: selected ? 2 : 1))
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
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.lime))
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
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.panel.opacity(0.85)))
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
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius + 4).stroke(Theme.stroke))
    }
}

/// Ring used for scores and level progress.
struct ScoreRing: View {
    var progress: Double
    var color: Color = Theme.lime
    var lineWidth: CGFloat = 10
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
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textDim)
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
