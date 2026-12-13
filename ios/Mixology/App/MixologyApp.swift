import SwiftUI
import UserNotifications
import SwiftData

@main
struct MixologyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        // iOS wakes the app now and then to check the team feed; new changes become notifications.
        .backgroundTask(.appRefresh(TeamStore.refreshTaskID)) {
            await TeamStore.shared.backgroundRefresh()
        }
    }
}

/// Opens the right recipe change when a team notification is tapped.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["change_id"] as? String else { return }
        await TeamStore.shared.open(changeID: id)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

struct RootView: View {
    @AppStorage(SettingsKey.onboarded) private var onboarded = false
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var team = TeamStore.shared
    @State private var showTeam = false
    @State private var intro = !LaunchLoader.played
    @State private var loaded = false
    @AppStorage(AppMode.key) private var modeRaw = AppMode.mixologist.rawValue
    @AppStorage(AppMode.chosenKey) private var modeChosen = false
    @State private var tab: AppTab = .tonight

    private var mode: AppMode { AppMode(rawValue: modeRaw) ?? .mixologist }

    var body: some View {
        Group {
            if !onboarded {
                OnboardingView { onboarded = true }
            } else if !modeChosen {
                ChooseModeView { m in
                    modeRaw = m.rawValue
                    tab = m == .lead && team.team == nil ? .team : .tonight
                    withAnimation(.easeOut(duration: 0.3)) { modeChosen = true }
                }
            } else {
                mainTabs
            }
        }
        .onChange(of: phase) { _, p in
            if p == .active {
                Task { await CloudSync.pushPending(context) }
                Task { if team.team != nil { await team.refresh() } }
            }
            if p == .background, team.team != nil { TeamStore.scheduleRefresh() }
        }
        .overlay(alignment: .top) {
            if let c = team.banner, onboarded {
                TeamChangeBanner(change: c, onOpen: {
                    team.banner = nil
                    team.opening = c
                }, onClose: { withAnimation { team.banner = nil } })
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: c.id) {
                    try? await Task.sleep(for: .seconds(10))
                    withAnimation { if team.banner?.id == c.id { team.banner = nil } }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: team.banner?.id)
        .sheet(item: Binding(get: { team.opening }, set: { team.opening = $0 })) { c in
            NavigationStack { ChangeDetailView(change: c) }
        }
        .sheet(isPresented: $showTeam) { TeamView() }
        .onOpenURL { url in
            guard let code = TeamCode.from(url: url) else { return }
            team.joinCode = code
            showTeam = true
        }
        .overlay {
            if intro {
                LaunchIntroView(loaded: loaded) {
                    withAnimation(.easeOut(duration: 0.45)) { intro = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task {
            guard intro else { return }
            LaunchLoader.played = true
            await LaunchLoader.run()
            loaded = true
        }
    }

    private var mainTabs: some View {
        let tabs = AppTab.tabs(for: mode)
        return TabView(selection: $tab) {
            ForEach(tabs) { t in
                screen(t)
                    .tag(t)
                    .toolbar(.hidden, for: .tabBar)
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: IconTabBar.height) }
            }
        }
        .overlay(alignment: .bottom) {
            IconTabBar(tabs: tabs, selection: $tab,
                       badges: team.unseen.contains { $0.mine != true } ? [.tonight: team.unseen.count] : [:])
        }
        .environment(\.openTab) { t in
            withAnimation(.easeOut(duration: 0.2)) { tab = tabs.contains(t) ? t : .me }
        }
        .onChange(of: modeRaw) { _, _ in
            if !AppTab.tabs(for: mode).contains(tab) { tab = .tonight }
        }
    }

    @ViewBuilder private func screen(_ t: AppTab) -> some View {
        switch t {
        case .tonight: TonightView()
        case .team: TeamView(asTab: true)
        case .book: HouseBookView()
        case .practice: PracticeHubView()
        case .me: MeView()
        }
    }
}
