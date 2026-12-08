import SwiftUI
import SwiftData

struct SessionSummaryView: View {
    let model: SessionViewModel
    let saved: WorkoutSession?
    var onDone: () -> Void
    @Query private var sessions: [WorkoutSession]

    private var snapshot: SessionSnapshot? { saved?.snapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SET COMPLETE").font(.display(36)).foregroundStyle(.white)
                        Text("\(model.spec.name) · \(model.reps.count) of \(model.target) reps · \(Fmt.duration(model.elapsed))")
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
                    }
                    Spacer()
                }

                HStack(spacing: 18) {
                    ZStack {
                        ScoreRing(progress: Double(model.averageScore) / 100, color: Theme.scoreColor(model.averageScore), lineWidth: 12)
                        VStack(spacing: 0) {
                            Text("\(model.averageScore)").font(.display(52)).foregroundStyle(.white)
                            Text("avg score").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textDim)
                        }
                    }
                    .frame(width: 140, height: 140)
                    VStack(alignment: .leading, spacing: 10) {
                        StatTile(label: "Best rep", value: "\(model.reps.map(\.score).max() ?? 0)", tint: Theme.lime)
                        StatTile(label: "XP earned", value: "+\(snapshot.map(XP.forSession) ?? 0)", tint: Theme.cyan)
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform").foregroundStyle(Theme.lime)
                            Text("Hope's recap").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        }
                        if model.recap.isEmpty && model.aiCoach {
                            HStack(spacing: 8) { ProgressView().tint(Theme.lime); Text("Hope is reviewing your set…").foregroundStyle(Theme.textDim) }
                                .font(.system(size: 15))
                        } else {
                            Text(model.recap.isEmpty ? model.localRecap() : model.recap)
                                .font(.system(size: 16)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                SectionHeader(title: "Reps")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.reps) { r in
                            RepCard(index: r.index, score: r.score, checks: r.checks,
                                    tints: Dictionary(uniqueKeysWithValues: model.spec.checks.map { ($0.id, $0.tint) }))
                        }
                    }
                }

                let faults = faultCounts
                if !faults.isEmpty {
                    SectionHeader(title: "Work on next", trailing: "reps missed")
                    ForEach(faults.indices, id: \.self) { i in
                        HStack {
                            Rectangle().fill(Theme.pink).frame(width: 11, height: 11)
                            Text(faults[i].0).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                            Spacer()
                            Text("\(faults[i].1)×").font(.displayBold(20)).foregroundStyle(Theme.pink)
                        }
                        .frame(minHeight: 28)
                    }
                }

                let newBadges = newlyUnlocked
                if !newBadges.isEmpty {
                    SectionHeader(title: "Unlocked")
                    ForEach(newBadges) { a in
                        HStack(spacing: 12) {
                            Image(systemName: a.symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 44, height: 44).background(Circle().fill(Theme.amber))
                            VStack(alignment: .leading) {
                                Text(a.title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                Text(a.detail).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            }
                        }
                    }
                }

                PrimaryButton(title: "Done", symbol: "checkmark", action: onDone).padding(.top, 8)
            }
            .padding(20)
        }
        .background(Theme.bg.opacity(0.96).ignoresSafeArea())
    }

    private var faultCounts: [(String, Int)] {
        var f: [String: Int] = [:]
        for r in model.reps { for c in r.checks where !c.passed { f[c.label, default: 0] += 1 } }
        return f.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }
    }

    private var newlyUnlocked: [Achievement] {
        guard let saved else { return [] }
        let all = sessions.map(\.snapshot)
        let before = Stats(sessions: all.filter { $0.id != saved.id }).unlocked
        let after = Stats(sessions: all).unlocked
        return after.filter { !before.contains($0) }
    }
}
