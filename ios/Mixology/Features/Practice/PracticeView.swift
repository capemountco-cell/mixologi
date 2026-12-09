import SwiftUI
import SwiftData

struct PracticeView: View {
    @Query(sort: \BarSession.startedAt, order: .reverse) private var sessions: [BarSession]
    @AppStorage(SettingsKey.name) private var name = ""
    @State private var picked: TechniqueSpec?

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    todayCard
                    NavigationLink { ShakeSchoolView() } label: { ShakeSchoolCard() }
                        .buttonStyle(.plain)
                    if let acc = stats.recentPourAccuracy {
                        Card {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Pour accuracy").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
                                    Text("average error, last 20 pours").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                                }
                                Spacer()
                                Text("±\(Fmt.one(acc))%").font(.display(36)).foregroundStyle(acc <= 8 ? Theme.lime : Theme.amber)
                            }
                        }
                    }
                    SectionHeader(title: "Techniques", trailing: "\(TechniqueCatalog.all.count) drills")
                    ForEach(TechniqueCatalog.all) { t in
                        Button { picked = t } label: { TechniqueRow(spec: t, best: stats.personalBest(t.id)) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(LuxeBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $picked) { t in TechniqueSetupSheet(spec: t, personalBest: stats.personalBest(t.id)) }
        }
    }

    private var header: some View {
        let s = stats
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Wordmark(width: 190)
                Text(name.isEmpty ? "Your AI bar coach" : "Bar's open, \(name)")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(s.streak > 0 ? Theme.amber : Theme.textFaint)
                    Text("\(s.streak)").font(.display(26)).foregroundStyle(Theme.text)
                }
                Text("LVL \(s.level) · \(XP.title(for: s.level))").font(.system(size: 13, weight: .regular)).foregroundStyle(Theme.cyan)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(s.streak) day streak, level \(s.level), \(XP.title(for: s.level))")
        }
    }

    private var todayCard: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let todays = stats.sessionsOn(today)
        let challenges = DailyChallenges.forDay(today)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Today's challenges").font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(challenges.filter { DailyChallenges.progress($0, sessions: todays) >= $0.goal }.count)/3")
                        .font(.displayBold(20)).foregroundStyle(Theme.lime)
                }
                ForEach(challenges) { c in ChallengeRow(challenge: c, progress: DailyChallenges.progress(c, sessions: todays)) }
            }
        }
    }
}

struct TechniqueRow: View {
    var spec: TechniqueSpec
    var best: Int
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: spec.symbol)
                .font(.brand(24, .regular)).foregroundStyle(Theme.lime)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 3) {
                Text(spec.name.uppercased()).font(.display(24)).foregroundStyle(Theme.text)
                Text(spec.tagline).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Rectangle().fill(i < spec.difficulty ? Theme.lavender : Theme.chip).frame(width: 16, height: 4)
                    }
                    Text("\(spec.checks.count) technique checks").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textFaint)
                        .padding(.leading, 4)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(best > 0 ? "\(best)" : "–").font(.display(30)).foregroundStyle(best > 0 ? Theme.scoreColor(best) : Theme.textFaint)
                Text("best").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textDim)
            }
        }
        .padding(12)
        .frame(minHeight: 76)
        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius + 4).stroke(Theme.stroke))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens set-up for \(spec.name)")
    }
}

struct TechniqueSetupSheet: View {
    let spec: TechniqueSpec
    let personalBest: Int
    @Environment(\.dismiss) private var dismiss
    @State private var attempts = 3
    @State private var targetMl = 30.0
    @State private var session: SessionViewModel?

    private var configured: TechniqueSpec { spec.kind == .pour ? spec.with(TechniqueTargets(ml: targetMl)) : spec }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Capsule().fill(Theme.chip).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                HStack(spacing: 12) {
                    Image(systemName: spec.symbol).font(.brand(28, .regular)).foregroundStyle(Theme.lime)
                    VStack(alignment: .leading) {
                        Text(spec.name.uppercased()).font(.display(34)).foregroundStyle(Theme.text)
                        Text(personalBest > 0 ? "Personal best \(personalBest)" : "No attempts yet")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Camera set-up", systemImage: "camera.viewfinder").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.lime)
                        Text(spec.cameraHint).font(.system(size: 15)).foregroundStyle(Theme.text)
                        Text(spec.kind == .pour
                             ? "Use water to practise. Pour volume is timed from your bottle tilt and your pourer's flow rate (set it in Profile)."
                             : "You'll see yourself mirrored with your working arm and hand tracked live.")
                            .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    }
                }
                if spec.kind == .pour {
                    chooser(title: "Target pour", values: [15, 22, 30, 45, 60], selected: Int(targetMl), label: { "\($0) ml" }) { targetMl = Double($0) }
                }
                chooser(title: "Attempts", values: spec.kind == .pour ? [3, 5, 8, 10] : [1, 2, 3, 5], selected: attempts, label: { "\($0)" }) { attempts = $0 }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Checks Hope scores every attempt").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
                    ForEach(configured.checks) { c in
                        HStack(spacing: 8) {
                            Rectangle().fill(Theme.tint(c.tint)).frame(width: 10, height: 10)
                            Text(c.label).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            Spacer()
                            Text(c.targetText).font(.system(size: 13, weight: .regular)).foregroundStyle(Theme.textFaint)
                        }
                    }
                }
                PrimaryButton(title: "Start", symbol: "play.fill") {
                    session = SessionViewModel(plan: .technique(configured, attempts: attempts), settings: .load(), personalBest: personalBest)
                }
            }
            .padding(20)
        }
        .background(LuxeBackground())
        .presentationDetents([.large])
        .onAppear { attempts = spec.defaultAttempts; targetMl = spec.targetMl }
        .fullScreenCover(item: $session, onDismiss: { dismiss() }) { m in SessionView(model: m) }
    }

    private func chooser(title: String, values: [Int], selected: Int, label: @escaping (Int) -> String, pick: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
            HStack(spacing: 6) {
                ForEach(values, id: \.self) { n in
                    Button { pick(n) } label: {
                        Text(label(n)).font(.displayBold(20))
                            .foregroundStyle(selected == n ? Color.black : .white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 3).fill(selected == n ? Theme.cyan : Theme.chip))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(label(n))")
                    .accessibilityAddTraits(selected == n ? .isSelected : [])
                }
            }
        }
    }
}

extension SessionViewModel: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

struct ChallengeRow: View {
    var challenge: Challenge
    var progress: Int
    var body: some View {
        let done = progress >= challenge.goal
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.brand(20)).foregroundStyle(done ? Theme.lime : Theme.textFaint)
            VStack(alignment: .leading, spacing: 4) {
                Text(challenge.title).font(.system(size: 15, weight: .medium)).foregroundStyle(done ? Theme.textDim : .white)
                    .strikethrough(done)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Theme.chip)
                        Rectangle().fill(done ? Theme.lime : Theme.cyan)
                            .frame(width: g.size.width * min(1, Double(progress) / Double(max(1, challenge.goal))))
                    }
                }
                .frame(height: 4)
            }
            Text("\(min(progress, challenge.goal))/\(challenge.goal)").font(.displayBold(18)).foregroundStyle(Theme.textDim)
                .frame(minWidth: 44, alignment: .trailing)
            Text("+\(challenge.xp)").font(.system(size: 12, weight: .regular)).foregroundStyle(.black)
                .padding(.horizontal, 6).padding(.vertical, 3).background(Capsule().fill(done ? Theme.lime : Theme.lavender))
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
