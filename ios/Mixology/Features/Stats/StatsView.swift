import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @State private var filter: String = "all"

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }
    private var filtered: [WorkoutSession] { filter == "all" ? sessions : sessions.filter { $0.exerciseID == filter } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("PROGRESS").font(.display(40)).foregroundStyle(.white)
                    levelCard
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        Card { StatTile(label: "Total reps", value: "\(stats.totalReps)") }
                        Card { StatTile(label: "Perfect", value: "\(stats.perfectReps)", tint: Theme.lime) }
                        Card { StatTile(label: "Best streak", value: "\(stats.bestStreak)d", tint: Theme.amber) }
                    }
                    filterBar
                    if filtered.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No sessions yet").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                                Text("Finish a set on the Train tab and your scores will chart here.")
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
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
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
                    Text("\(s.level)").font(.display(36)).foregroundStyle(.white)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(XP.title(for: s.level).uppercased()).font(.display(26)).foregroundStyle(.white)
                    Text("\(s.totalXP) XP · \(XP.threshold(level: s.level + 1) - s.totalXP) to level \(s.level + 1)")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                    Text("This week: \(s.weekReps) reps").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.lime)
                }
                Spacer()
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("all", "All")
                ForEach(ExerciseCatalog.all) { chip($0.id, $0.name) }
            }
        }
    }

    private func chip(_ id: String, _ title: String) -> some View {
        Button { filter = id } label: {
            Text(title).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(filter == id ? Color.black : .white)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 3).fill(filter == id ? Theme.cyan : Theme.chip))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == id ? .isSelected : [])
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
    let session: WorkoutSession
    var body: some View {
        let s = session.snapshot
        HStack(spacing: 12) {
            Image(systemName: session.exercise?.symbol ?? "figure.mixed.cardio").font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.lime).frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 2) {
                Text(session.exercise?.name ?? session.exerciseID).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                Text("\(s.reps) reps · \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            Text("\(s.avgScore)").font(.display(30)).foregroundStyle(Theme.scoreColor(s.avgScore))
            Image(systemName: "chevron.right").foregroundStyle(Theme.textFaint)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
        .contentShape(Rectangle())
    }
}

struct SessionDetailView: View {
    let session: WorkoutSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        let s = session.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text((session.exercise?.name ?? session.exerciseID).uppercased()).font(.display(36)).foregroundStyle(.white)
                Text(session.startedAt.formatted(date: .complete, time: .shortened)).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Card { StatTile(label: "Avg score", value: "\(s.avgScore)", tint: Theme.scoreColor(s.avgScore)) }
                    Card { StatTile(label: "Best rep", value: "\(s.bestScore)", tint: Theme.lime) }
                    Card { StatTile(label: "Reps", value: "\(s.reps)/\(s.targetReps)") }
                    Card { StatTile(label: "XP", value: "+\(XP.forSession(s))", tint: Theme.cyan) }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Rep scores")
                        Chart {
                            ForEach(Array(s.repScores.enumerated()), id: \.offset) { i, v in
                                BarMark(x: .value("Rep", i + 1), y: .value("Score", v)).foregroundStyle(Theme.scoreColor(v))
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(Theme.textDim) } }
                        .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel().foregroundStyle(Theme.textDim) } }
                        .frame(height: 150)
                    }
                }
                if !session.coachRecap.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Hope's recap", systemImage: "waveform").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.lime)
                            Text(session.coachRecap).font(.system(size: 15)).foregroundStyle(.white)
                        }
                    }
                }
                if !s.faultCounts.isEmpty {
                    SectionHeader(title: "Faults", trailing: "reps")
                    let faults = s.faultCounts.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
                    ForEach(faults.indices, id: \.self) { i in
                        HStack {
                            Text(faults[i].0).font(.system(size: 15)).foregroundStyle(.white)
                            Spacer()
                            Text("\(faults[i].1)×").font(.displayBold(20)).foregroundStyle(Theme.pink)
                        }
                        .frame(minHeight: 28)
                    }
                }
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete session", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Theme.pink)
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .confirmationDialog("Delete this session?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(session)
                try? context.save()
                dismiss()
            }
        }
    }
}
