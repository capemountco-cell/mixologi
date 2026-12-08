import SwiftUI
import SwiftData

struct ChallengesView: View {
    @Query private var sessions: [BarSession]
    static let weeklyGoal = 60

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("CHALLENGES").font(.display(40)).foregroundStyle(.white)
                    weekly
                    daily
                    SectionHeader(title: "Achievements", trailing: "\(stats.unlocked.count)/\(Achievements.all.count)")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        let unlocked = Set(stats.unlocked.map(\.id))
                        ForEach(Achievements.all) { a in AchievementTile(achievement: a, unlocked: unlocked.contains(a.id)) }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var weekly: some View {
        let reps = stats.weekAttempts
        let p = Double(reps) / Double(Self.weeklyGoal)
        return Card {
            HStack(spacing: 16) {
                ZStack {
                    ScoreRing(progress: p, color: p >= 1 ? Theme.lime : Theme.lavender, lineWidth: 10)
                    VStack(spacing: 0) {
                        Text("\(reps)").font(.display(30)).foregroundStyle(.white)
                        Text("/\(Self.weeklyGoal)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textDim)
                    }
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text("WEEKLY MILESTONE").font(.display(22)).foregroundStyle(.white)
                    Text(p >= 1 ? "Milestone hit. Keep the streak alive!" : "\(Self.weeklyGoal - reps) measured attempts to this week's milestone.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundStyle(Theme.amber)
                        Text("\(stats.streak)-day streak").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.amber)
                    }
                }
                Spacer()
            }
        }
    }

    private var daily: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let todays = stats.sessionsOn(today)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Today").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("New challenges at midnight").font(.system(size: 12)).foregroundStyle(Theme.textFaint)
                }
                ForEach(DailyChallenges.forDay(today)) { c in ChallengeRow(challenge: c, progress: DailyChallenges.progress(c, sessions: todays)) }
            }
        }
    }
}

struct AchievementTile: View {
    var achievement: Achievement
    var unlocked: Bool
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: achievement.symbol)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(unlocked ? Color.black : Theme.textFaint)
                .frame(width: 54, height: 54)
                .background(Circle().fill(unlocked ? Theme.amber : Theme.chip))
            Text(achievement.title).font(.system(size: 13, weight: .bold)).foregroundStyle(unlocked ? .white : Theme.textDim)
                .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.8)
            Text(achievement.detail).font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                .multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 130)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
        .opacity(unlocked ? 1 : 0.75)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(achievement.title), \(unlocked ? "unlocked" : "locked"). \(achievement.detail)")
    }
}
