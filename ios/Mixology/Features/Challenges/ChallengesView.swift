import SwiftUI
import SwiftData

struct ChallengesView: View {
    /// True when pushed inside another screen's navigation.
    var embedded = false
    @Query private var sessions: [BarSession]
    static let weeklyGoal = 60

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }

    var body: some View {
        MaybeStack(embedded: embedded) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    weekly
                    daily
                    GoldHeader(title: "Achievements", trailing: "\(stats.unlocked.count)/\(Achievements.all.count)")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        let unlocked = Set(stats.unlocked.map(\.id))
                        ForEach(Achievements.all) { a in AchievementTile(achievement: a, unlocked: unlocked.contains(a.id)) }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
            }
            .background(LuxeBackground())
            .screenTitle("Challenges")
        }
    }

    private var weekly: some View {
        let reps = stats.weekAttempts
        let p = Double(reps) / Double(Self.weeklyGoal)
        return Card {
            HStack(spacing: 16) {
                ZStack {
                    ScoreRing(progress: p, color: Theme.gold, lineWidth: 10)
                    VStack(spacing: 0) {
                        Text("\(reps)").font(.display(30)).foregroundStyle(Theme.text)
                        Text("/\(Self.weeklyGoal)").font(.system(size: 12)).foregroundStyle(Theme.textDim)
                    }
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weekly milestone").font(.brand(15, .medium)).tracking(1.5).textCase(.uppercase).foregroundStyle(Theme.text)
                    Text(p >= 1 ? "Milestone hit. Keep the streak alive!" : "\(Self.weeklyGoal - reps) measured attempts to this week's milestone.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill").font(.system(size: 12))
                        Text("\(stats.streak)-day streak").font(.system(size: 14))
                    }
                    .foregroundStyle(Theme.amber)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var daily: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let todays = stats.sessionsOn(today)
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today").font(.system(size: 17)).foregroundStyle(Theme.text)
                    Spacer()
                    Text("New challenges at midnight").font(.system(size: 12)).foregroundStyle(Theme.textFaint)
                }
                ForEach(DailyChallenges.forDay(today)) { c in DailyRow(challenge: c, progress: DailyChallenges.progress(c, sessions: todays)) }
            }
        }
    }
}

struct AchievementTile: View {
    var achievement: Achievement
    var unlocked: Bool
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: achievement.symbol)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.gold)
                .frame(height: 26)
            Text(achievement.title).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 92)
        .glass(Theme.radius)
        .opacity(unlocked ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(achievement.title), \(unlocked ? "unlocked" : "locked"). \(achievement.detail)")
    }
}

/// One of today's challenges: name and count, with a gold bar under it.
struct DailyRow: View {
    var challenge: Challenge
    var progress: Int
    var body: some View {
        let shown = min(progress, challenge.goal)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(challenge.title).font(.system(size: 15)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(shown)/\(challenge.goal)").font(.system(size: 15)).foregroundStyle(Theme.textDim).monospacedDigit()
            }
            GoldBar(progress: Double(shown) / Double(max(1, challenge.goal)))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(challenge.title), \(shown) of \(challenge.goal)")
    }
}
