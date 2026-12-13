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
                VStack(alignment: .leading, spacing: 16) {
                    levelCard
                    HStack(spacing: 10) {
                        NumberTile(value: "\(stats.totalAttempts)", label: "Attempts")
                        NumberTile(value: "\(stats.drinksMade)", label: "Drinks", tint: Theme.cyan)
                        NumberTile(value: "\(stats.bestStreak)d", label: "Best streak", tint: Theme.amber)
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
                        GoldHeader(title: "History", trailing: "\(filtered.count) sessions")
                        ForEach(filtered) { s in
                            NavigationLink(value: s.id) { SessionRow(session: s) }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
            }
            .background(LuxeBackground())
            .screenTitle("Progress")
            .navigationDestination(for: UUID.self) { id in
                if let s = sessions.first(where: { $0.id == id }) { SessionDetailView(session: s) }
            }
        }
    }

    private var levelCard: some View {
        let s = stats
        let next = XP.threshold(level: s.level + 1)
        return Card {
            HStack(spacing: 16) {
                VStack(spacing: 0) {
                    Text("Level").font(.caps(9)).tracking(1.6).textCase(.uppercase).foregroundStyle(Theme.textDim)
                    Text("\(s.level)").font(.display(30)).foregroundStyle(Theme.text)
                }
                .frame(width: 76, height: 76)
                .overlay(Circle().stroke(Theme.gold, lineWidth: 2))
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(s.totalXP.formatted()) XP · \((next - s.totalXP).formatted()) to level \(s.level + 1)")
                        .font(.system(size: 15)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    GoldBar(progress: XP.levelProgress(for: s.totalXP))
                    Text("This week: \(s.weekAttempts) attempts").font(.system(size: 14)).foregroundStyle(Theme.textDim)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Level \(s.level), \(XP.title(for: s.level)). \(s.totalXP) XP, \(next - s.totalXP) to level \(s.level + 1). This week: \(s.weekAttempts) attempts")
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
            Text(title).font(.system(size: 14))
                .foregroundStyle(filter == id ? Color(hex: 0x0A0906) : Theme.textDim)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(Capsule().fill(filter == id ? Theme.gold : Theme.chip))
                .overlay(Capsule().stroke(filter == id ? Color.clear : Theme.stroke, lineWidth: 1))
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
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Average score").capsLabel(Theme.gold)
                    Spacer()
                    Text("last \(pts.count)").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                }
                Chart {
                    ForEach(Array(pts.enumerated()), id: \.offset) { i, s in
                        LineMark(x: .value("Session", i), y: .value("Score", s.snapshot.avgScore))
                            .foregroundStyle(Theme.gold)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                    if let last = pts.last {
                        PointMark(x: .value("Session", pts.count - 1), y: .value("Score", last.snapshot.avgScore))
                            .foregroundStyle(Theme.gold).symbolSize(60)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .trailing, values: [25, 50, 75]) { _ in AxisGridLine().foregroundStyle(Theme.stroke) } }
                .frame(height: 130)
                .accessibilityLabel("Average score per session, last \(pts.count)")
                .accessibilityValue(pts.last.map { "Latest \($0.snapshot.avgScore)" } ?? "")
            }
        }
    }
}

struct SessionRow: View {
    let session: BarSession
    var body: some View {
        let s = session.snapshot
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title).font(.system(size: 16)).foregroundStyle(Theme.text)
                Text("\(s.attempts.count) measured · \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            Text("\(s.avgScore)").font(.display(28)).foregroundStyle(Theme.gold)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 64)
        .glass(Theme.radius + 4)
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
