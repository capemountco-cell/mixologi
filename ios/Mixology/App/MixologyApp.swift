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
        tab.configureWithTransparentBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        tab.backgroundColor = UIColor(red: 0.06, green: 0.055, blue: 0.05, alpha: 0.82)
        tab.shadowColor = UIColor.white.withAlphaComponent(0.08)
        let item = UITabBarItemAppearance()
        let font = UIFont.systemFont(ofSize: 10, weight: .medium)
        item.normal.titleTextAttributes = [.font: font, .kern: 1.6, .foregroundColor: UIColor(Theme.textDim)]
        item.selected.titleTextAttributes = [.font: font, .kern: 1.6, .foregroundColor: UIColor(Theme.gold)]
        item.normal.iconColor = UIColor(Theme.textDim)
        item.selected.iconColor = UIColor(Theme.gold)
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item

        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: 34, weight: .thin), .foregroundColor: UIColor(Theme.text)]
        nav.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 13, weight: .medium), .kern: 2.4, .foregroundColor: UIColor(Theme.text)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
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
                    PracticeView().tabItem { Label("Craft", systemImage: "drop") }
                    HouseBookView().tabItem { Label("Book", systemImage: "book.closed") }
                    RecipesView().tabItem { Label("Recipes", systemImage: "wineglass") }
                    StatsView().tabItem { Label("History", systemImage: "chart.line.uptrend.xyaxis") }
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
