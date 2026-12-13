import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    /// True when pushed inside another screen's navigation.
    var embedded = false
    @Query(sort: \BarSession.startedAt, order: .reverse) private var sessions: [BarSession]
    @State private var filter: String = "all"

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }
    private var filtered: [BarSession] { filter == "all" ? sessions : filter == "recipes" ? sessions.filter { $0.mode == .recipe } : sessions.filter { $0.refID == filter } }

    var body: some View {
        MaybeStack(embedded: embedded) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("PROGRESS").font(.display(40)).foregroundStyle(Theme.text)
                    levelCard
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        Card { StatTile(label: "Attempts", value: "\(stats.totalAttempts)") }
                        Card { StatTile(label: "Drinks", value: "\(stats.drinksMade)", tint: Theme.lime) }
                        Card { StatTile(label: "Best streak", value: "\(stats.bestStreak)d", tint: Theme.amber) }
                    }
                    filterBar
                    if filtered.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No sessions yet").font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                                Text("Finish a drill on Practice or build a drink on Recipes and your scores will chart here.")
                                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            }
                        }
                    } else {
                        scoreChart
                        SectionHeader(title: "History", trailing: "\(filtered.count) sessions")
                        ForEach(filtered) { s in
                            NavigationLink(value: s.id) { SessionRow(session: s) }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .background(LuxeBackground())
            .toolbar(embedded ? .visible : .hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let s = sessions.first(where: { $0.id == id }) { SessionDetailView(session: s) }
            }
        }
    }

    private var levelCard: some View {
        let s = stats
        return Card {
            HStack(spacing: 16) {
                ZStack {
                    ScoreRing(progress: XP.levelProgress(for: s.totalXP), color: Theme.cyan, lineWidth: 8)
                    Text("\(s.level)").font(.display(36)).foregroundStyle(Theme.text)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(XP.title(for: s.level).uppercased()).font(.display(26)).foregroundStyle(Theme.text)
                    Text("\(s.totalXP) XP · \(XP.threshold(level: s.level + 1) - s.totalXP) to level \(s.level + 1)")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                    Text("This week: \(s.weekAttempts) attempts").font(.system(size: 14, weight: .regular)).foregroundStyle(Theme.lime)
                }
                Spacer()
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("all", "All")
                ForEach(TechniqueCatalog.all) { chip($0.id, $0.name) }
                chip("recipes", "Recipes")
            }
        }
    }

    private func chip(_ id: String, _ title: String) -> some View {
        Button { filter = id } label: {
            Text(title).font(.system(size: 15, weight: .regular))
                .foregroundStyle(filter == id ? Color.black : .white)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 3).fill(filter == id ? Theme.cyan : Theme.chip))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == id ? .isSelected : [])
    }

    private var pourChart: some View {
        let errs = Array(stats.pourErrors.suffix(30))
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Pour accuracy", trailing: "last \(errs.count) pours")
                Chart {
                    RectangleMark(xStart: .value("s", 0), xEnd: .value("e", errs.count + 1), yStart: .value("lo", -8), yEnd: .value("hi", 8))
                        .foregroundStyle(Theme.lime.opacity(0.12))
                    ForEach(Array(errs.enumerated()), id: \.offset) { i, e in
                        PointMark(x: .value("Pour", i + 1), y: .value("Error", max(-40, min(40, e))))
                            .foregroundStyle(abs(e) <= 8 ? Theme.lime : Theme.pink)
                    }
                    RuleMark(y: .value("Target", 0)).foregroundStyle(.white.opacity(0.4))
                }
                .chartYScale(domain: -40...40)
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .leading, values: [-30, 0, 30]) { v in
                    AxisGridLine().foregroundStyle(Theme.stroke)
                    AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") }.foregroundStyle(Theme.textDim) } }
                .frame(height: 140)
                Text("Green band is ±8% of target, the standard for a free pour.").font(.system(size: 12)).foregroundStyle(Theme.textDim)
            }
        }
    }

    private var scoreChart: some View {
        let pts = Array(filtered.prefix(30).reversed())
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Average score per session", trailing: "last \(pts.count)")
                Chart {
                    ForEach(pts) { s in
                        BarMark(x: .value("Session", s.startedAt, unit: .hour), y: .value("Score", s.snapshot.avgScore))
                            .foregroundStyle(Theme.scoreColor(s.snapshot.avgScore))
                    }
                    RuleMark(y: .value("Great", 90)).foregroundStyle(Theme.lime.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
                .chartYScale(domain: 0...100)
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month()).foregroundStyle(Theme.textDim) } }
                .chartYAxis { AxisMarks(position: .leading, values: [0, 50, 100]) { _ in
                    AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel().foregroundStyle(Theme.textDim) } }
                .frame(height: 160)
            }
        }
    }
}

struct SessionRow: View {
    let session: BarSession
    var body: some View {
        let s = session.snapshot
        HStack(spacing: 12) {
            Image(systemName: session.symbol).font(.brand(20, .regular))
                .foregroundStyle(Theme.lime).frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                Text("\(s.attempts.count) measured · \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            Text("\(s.avgScore)").font(.display(30)).foregroundStyle(Theme.scoreColor(s.avgScore))
        }
        .padding(10)
        .frame(minHeight: 64)
        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct SessionDetailView: View {
    let session: BarSession

    var body: some View {
        let s = session.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title.uppercased()).font(.display(36)).foregroundStyle(Theme.text)
                    Text("\(session.startedAt.formatted(date: .complete, time: .shortened)) · \(Fmt.duration(s.duration))")
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Card { StatTile(label: "Average", value: "\(s.avgScore)", tint: Theme.scoreColor(s.avgScore)) }
                    Card { StatTile(label: "Best", value: "\(s.bestScore)", tint: Theme.lime) }
                    Card { StatTile(label: "XP", value: "+\(XP.forSession(s))", tint: Theme.cyan) }
                }
                if !s.attempts.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Attempt scores")
                            Chart {
                                ForEach(Array(s.attempts.enumerated()), id: \.offset) { i, a in
                                    BarMark(x: .value("Attempt", i + 1), y: .value("Score", a.score)).foregroundStyle(Theme.scoreColor(a.score))
                                }
                            }
                            .chartYScale(domain: 0...100)
                            .chartYAxis { AxisMarks(position: .leading, values: [0, 50, 100]) { _ in
                                AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel().foregroundStyle(Theme.textDim) } }
                            .frame(height: 140)
                        }
                    }
                    SectionHeader(title: "Attempts")
                    ForEach(Array(s.attempts.enumerated()), id: \.offset) { i, a in
                        HStack {
                            Text("\(i + 1)").font(.displayBold(18)).foregroundStyle(Theme.textDim).frame(width: 28)
                            Text(TechniqueCatalog.spec(a.kind).name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                            Text(detail(a)).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            Spacer()
                            Text("\(a.score)").font(.displayBold(22)).foregroundStyle(Theme.scoreColor(a.score))
                        }
                        .frame(minHeight: 32)
                    }
                }
                if !s.faultCounts.isEmpty {
                    SectionHeader(title: "To work on", trailing: "times missed")
                    ForEach(s.faultCounts.sorted { $0.value > $1.value }, id: \.key) { f in
                        HStack {
                            Rectangle().fill(Theme.pink).frame(width: 11, height: 11)
                            Text(f.key).font(.system(size: 15)).foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(f.value)×").font(.displayBold(18)).foregroundStyle(Theme.pink)
                        }
                        .frame(minHeight: 28)
                    }
                }
                if !session.coachRecap.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Hope's recap", systemImage: "waveform").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.lime)
                            Text(session.coachRecap).font(.system(size: 15)).foregroundStyle(Theme.text)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(LuxeBackground())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ a: AttemptRecord) -> String {
        switch a.kind {
        case .pour:
            guard let ml = a.value(.pourMl) else { return "" }
            return "\(Fmt.num(ml)) ml" + (a.value(.pourError).map { " (" + ($0 >= 0 ? "+" : "") + Fmt.num($0) + "%)" } ?? "")
        case .shake: return String(format: "%.1f s · %.1f Hz", a.value(.shakeTime) ?? 0, a.value(.shakeRate) ?? 0)
        case .stir: return String(format: "%.0f s · %.1f/s", a.value(.stirTime) ?? 0, a.value(.stirRate) ?? 0)
        }
    }
}
