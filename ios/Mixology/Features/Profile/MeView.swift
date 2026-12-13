import SwiftUI
import PhotosUI

/// Me: your photo and name (shown on every change you make), which mode the app is in,
/// your alerts, and the way to your history, team and settings.
struct MeView: View {
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(AppMode.key) private var modeRaw = AppMode.mixologist.rawValue
    @AppStorage(TeamStore.alertsKey) private var specAlerts = true
    @State private var photo = ProfilePhoto.shared
    @State private var team = TeamStore.shared
    @State private var pick: PhotosPickerItem?
    @State private var sheet: Sheet?
    @FocusState private var editingName: Bool

    enum Sheet: String, Identifiable { case team, history, challenges; var id: String { rawValue } }

    private var mode: AppMode { AppMode(rawValue: modeRaw) ?? .mixologist }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    profile
                    modeSwitch
                    alerts
                    links
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(LuxeBackground())
            .toolbar(.hidden, for: .navigationBar)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: pick) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) { photo.set(data) }
                    pick = nil
                }
            }
            .sheet(item: $sheet) { s in
                switch s {
                case .team: TeamView()
                case .history: StatsView()
                case .challenges: ChallengesView().presentationDragIndicator(.visible)
                }
            }
        }
    }

    private var profile: some View {
        HStack(spacing: 16) {
            PhotosPicker(selection: $pick, matching: .images) {
                Avatar(name: name.isEmpty ? "You" : name, image: photo.image, size: 76, ring: true)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.black)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.gold))
                            .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
                            .offset(x: 4, y: 4)
                    }
            }
            .accessibilityLabel(photo.image == nil ? "Add your photo" : "Change your photo")
            .contextMenu {
                if photo.image != nil {
                    Button("Remove photo", systemImage: "trash", role: .destructive) { photo.remove() }
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                TextField("Your name", text: $name)
                    .font(.display(24)).foregroundStyle(Theme.text)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .focused($editingName)
                    .accessibilityLabel("Your name")
                Text("\(mode.title)\(team.team.map { " · \($0.name)" } ?? "")")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                Text("Shown on every change you make").font(.system(size: 12)).foregroundStyle(Theme.textFaint)
            }
        }
    }

    private var modeSwitch: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mode").capsLabel(Theme.gold)
            HStack(spacing: 0) {
                ForEach(AppMode.allCases) { m in
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { modeRaw = m.rawValue }
                    } label: {
                        Text(m.title).font(.caps(12)).tracking(2).textCase(.uppercase)
                            .foregroundStyle(mode == m ? Color.black : Theme.textDim)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(mode == m ? Theme.gold : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mode == m ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Capsule().fill(Theme.panel))
            .overlay(Capsule().stroke(Theme.stroke))
            Text(mode == .lead
                 ? "Lead adds the Team tab: change specs, see who has caught up, and invite people."
                 : "Mixologist keeps it simple: tonight, the house book, practice and you.")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var alerts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Alerts").capsLabel(Theme.textDim)
            Toggle(isOn: $specAlerts) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spec changes").font(.system(size: 16)).foregroundStyle(Theme.text)
                    Text(mode == .lead ? "When another lead changes a drink" : "When a lead changes a drink you know")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
            }
            .tint(Theme.gold)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glass(18)
            .onChange(of: specAlerts) { _, on in if on { Task { await TeamStore.requestAlertPermission() } } }
        }
    }

    private var links: some View {
        VStack(spacing: 0) {
            if mode == .mixologist {
                row(team.team.map { "Team · \($0.name)" } ?? "Join your team", "person.2") { sheet = .team }
                divider
            }
            row("Your history", "chart.line.uptrend.xyaxis") { sheet = .history }
            divider
            row("Challenges & badges", "rosette") { sheet = .challenges }
            divider
            NavigationLink { ProfileView() } label: { rowLabel("Hope & settings", "slider.horizontal.3") }
                .buttonStyle(.plain)
        }
        .glass(18)
    }

    private var divider: some View { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, 52) }

    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, symbol) }.buttonStyle(.plain)
    }

    private func rowLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.gold).frame(width: 22)
            Text(title).font(.system(size: 16)).foregroundStyle(Theme.text)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}
