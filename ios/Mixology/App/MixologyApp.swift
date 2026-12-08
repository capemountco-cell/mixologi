import SwiftUI
import SwiftData

@main
struct MixologyApp: App {
    let container: ModelContainer = {
        do { return try ModelContainer(for: BarSession.self, SavedRecipe.self) }
        catch {
            // A broken store should never block practice: fall back to memory for this launch.
            return try! ModelContainer(for: BarSession.self, SavedRecipe.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }()

    init() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(Theme.panel)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(Theme.lime)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @AppStorage(SettingsKey.onboarded) private var onboarded = false
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if onboarded {
                TabView {
                    PracticeView().tabItem { Label("Practice", systemImage: "drop.fill") }
                    RecipesView().tabItem { Label("Recipes", systemImage: "wineglass.fill") }
                    StatsView().tabItem { Label("Progress", systemImage: "chart.bar.fill") }
                    ChallengesView().tabItem { Label("Challenges", systemImage: "trophy.fill") }
                    ProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle") }
                }
            } else {
                OnboardingView { onboarded = true }
            }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await CloudSync.pushPending(context) } }
        }
    }
}
