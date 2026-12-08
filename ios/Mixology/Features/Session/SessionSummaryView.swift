import SwiftUI
import SwiftData

struct SessionSummaryView: View {
    let model: SessionViewModel
    let saved: BarSession?
    var onDone: () -> Void
    @Query private var sessions: [BarSession]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.recipe == nil ? "ROUND COMPLETE" : (model.recipeComplete ? "DRINK SERVED" : "BUILD STOPPED"))
                        .font(.display(36)).foregroundStyle(Theme.text)
                    Text("\(model.headerTitle) · \(model.attempts.count) measured · \(Fmt.duration(model.elapsed))")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
                }

                HStack(spacing: 18) {
                    ZStack {
                        ScoreRing(progress: Double(model.averageScore) / 100, color: Theme.scoreColor(model.averageScore), lineWidth: 12)
                        VStack(spacing: 0) {
                            Text("\(model.averageScore)").font(.display(52)).foregroundStyle(Theme.text)
                            Text("avg score").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textDim)
                        }
                    }
                    .frame(width: 140, height: 140)
                    VStack(alignment: .leading, spacing: 10) {
                        StatTile(label: "Best", value: "\(model.attempts.map(\.score).max() ?? 0)", tint: Theme.lime)
                        StatTile(label: "XP earned", value: "+\(saved.map { XP.forSession($0.snapshot) } ?? 0)", tint: Theme.cyan)
                    }
                }

                if !pourErrors.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Pours", trailing: "vs target")
                            ForEach(Array(pourRows.enumerated()), id: \.offset) { _, row in
                                HStack {
                                    Text(row.0).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                                    Spacer()
                                    Text(row.1).font(.displayBold(20)).foregroundStyle(row.2 ? Theme.lime : Theme.pink)
                                }
                                .frame(minHeight: 26)
                            }
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform").foregroundStyle(Theme.lime)
                            Text("Hope's recap").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
                        }
                        if model.recap.isEmpty && model.settings.aiCoach && !model.attempts.isEmpty {
                            HStack(spacing: 8) { ProgressView().tint(Theme.lime); Text("Hope is reviewing your work…").foregroundStyle(Theme.textDim) }
                                .font(.system(size: 15))
                        } else {
                            Text(model.recap.isEmpty ? model.localRecap() : model.recap)
                                .font(.system(size: 16)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if !model.attempts.isEmpty {
                    SectionHeader(title: "Attempts")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(model.attempts.enumerated()), id: \.offset) { i, a in
                                let s = model.attemptSpecs[i]
                                RepCard(label: a.kind == .pour ? a.headline : s.name.lowercased(), score: a.score, checks: a.checks,
                                        tints: Dictionary(uniqueKeysWithValues: s.checks.map { ($0.id, $0.tint) }), done: true)
                            }
                        }
                    }
                }

                let faults = model.faultCounts.sorted { $0.value > $1.value }.prefix(3)
                if !faults.isEmpty {
                    SectionHeader(title: "Work on next", trailing: "times missed")
                    ForEach(Array(faults), id: \.key) { f in
                        HStack {
                            Rectangle().fill(Theme.pink).frame(width: 11, height: 11)
                            Text(f.key).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(f.value)×").font(.displayBold(20)).foregroundStyle(Theme.pink)
                        }
                        .frame(minHeight: 28)
                    }
                }

                let newBadges = newlyUnlocked
                if !newBadges.isEmpty {
                    SectionHeader(title: "Unlocked")
                    ForEach(newBadges) { a in
                        HStack(spacing: 12) {
                            Image(systemName: a.symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(.black)
                                .frame(width: 44, height: 44).background(Circle().fill(Theme.amber))
                            VStack(alignment: .leading) {
                                Text(a.title).font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                                Text(a.detail).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            }
                        }
                    }
                }

                PrimaryButton(title: "Done", symbol: "checkmark", action: onDone).padding(.top, 8)
            }
            .padding(20)
        }
        .background(LuxeBackground())
    }

    private var pourErrors: [Double] { model.attempts.compactMap { $0.values[.pourError] } }

    private var pourRows: [(String, String, Bool)] {
        model.attempts.enumerated().compactMap { i, a in
            guard a.kind == .pour, let ml = a.values[.pourMl], let err = a.values[.pourError] else { return nil }
            let target = model.attemptSpecs[i].targetMl
            return ("\(Fmt.num(ml)) ml of \(Fmt.num(target))", (err >= 0 ? "+" : "") + Fmt.num(err) + "%", abs(err) <= 8)
        }
    }

    private var newlyUnlocked: [Achievement] {
        guard let saved else { return [] }
        let all = sessions.map(\.snapshot)
        let before = Stats(sessions: all.filter { $0.id != saved.id }).unlocked
        let after = Stats(sessions: all).unlocked
        return after.filter { !before.contains($0) }
    }
}
