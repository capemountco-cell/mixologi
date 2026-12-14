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
        // UI tests seed the starting mode this way: a "-app.mode" launch argument would pin the
        // setting for the whole run, so switching mode on Me could never take effect.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-uitest.seed.mode"), i + 1 < args.count {
            UserDefaults.standard.set(args[i + 1], forKey: AppMode.key)
        }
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
    @State private var keyboardUp = false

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
                Task { await LiveBook.shared.refresh() }
                Task { if team.team != nil { await team.refresh() } }
                WidgetWriter.setNeedsUpdate()
            }
            if p == .background {
                WidgetWriter.update()
                if team.team != nil { TeamStore.scheduleRefresh() }
            }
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
        .overlay(alignment: .top) {
            if let t = team.toast, onboarded, team.banner == nil {
                TeamToast(toast: t) {
                    team.toast = nil
                    if let id = t.changeID { Task { await team.open(changeID: id) } }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: t.id) {
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation { if team.toast?.id == t.id { team.toast = nil } }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: team.toast?.id)
        .onChange(of: team.opening?.id) { _, id in
            if id != nil, modeChosen { tab = .tonight }
        }
        .sheet(isPresented: $showTeam) { TeamView() }
        .onOpenURL { url in
            if handleWidgetLink(url) { return }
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
        .task { await LiveBook.shared.refresh() }
        .task {
            guard intro else { return }
            LaunchLoader.played = true
            await LaunchLoader.run()
            loaded = true
        }
    }

    private var mainTabs: some View {
        let tabs = AppTab.tabs(for: mode)
        // The bar sits under the screens, not over them, so no screen can scroll content behind it.
        return VStack(spacing: 0) {
            TabView(selection: $tab) {
                ForEach(tabs) { t in
                    screen(t)
                        .tag(t)
                        .toolbar(.hidden, for: .tabBar)
                }
            }
            // Changing mode adds or removes the Team tab; a TabView whose pages change under it can
            // leave the selected page blank, so start it fresh for each mode (the selected tab is kept).
            .id(modeRaw)
            .overlay(alignment: .top) { StatusBarScrim() }
            if !keyboardUp {
                IconTabBar(tabs: tabs, selection: $tab,
                           badges: team.unseen.contains { $0.mine != true } ? [.tonight: team.unseen.count] : [:])
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        // Like the system tab bar, ours steps aside while the keyboard is up.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .environment(\.openTab) { t in
            withAnimation(.easeOut(duration: 0.2)) { tab = tabs.contains(t) ? t : .me }
        }
        .onChange(of: modeRaw) { _, _ in
            if !AppTab.tabs(for: mode).contains(tab) { tab = .tonight }
            WidgetWriter.update()
        }
    }

    /// Links from the widgets: mixology://open/<tab or action> and mixology://change/<id>.
    private func handleWidgetLink(_ url: URL) -> Bool {
        guard url.scheme == "mixology", url.host == "open" || url.host == "change" else { return false }
        guard onboarded, modeChosen else { return true }
        let id = url.lastPathComponent
        if url.host == "change" {
            tab = .tonight
            Task { await team.open(changeID: id) }
            return true
        }
        let tabs = AppTab.tabs(for: mode)
        switch id {
        case "book", "study": tab = .book
        case "practice": tab = .practice
        case "team": tab = tabs.contains(.team) ? .team : .tonight
        case "change-spec":
            tab = .tonight
            if team.canEdit { team.wantsChangeSpec = true }
        case "remind":
            tab = .tonight
            if team.isLead { Task { await team.remind() } }
        default: tab = .tonight
        }
        return true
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

/// A short note over the app: a reminder from your lead, or a lead alert. Tap to open the change.
struct TeamToast: View {
    var toast: TeamStore.Toast
    var onTap: () -> Void
    @State private var photos = PhotoCache.shared

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let name = toast.name {
                    Avatar(name: name, image: photos.image(for: toast.photo), size: 34)
                } else {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.gold)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.panelRaised))
                }
                Text(toast.text).font(.system(size: 15)).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panelRaised))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.gold.opacity(0.3)))
            .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .accessibilityHint(toast.changeID == nil ? "" : "Opens the change")
    }
}
