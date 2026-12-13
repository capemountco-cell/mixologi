import Foundation
import UIKit
import Observation
import UserNotifications
import BackgroundTasks

/// The bar team: its join code, members, and the "What changed" feed of recipe changes.
/// Checks for changes when the app opens and in background refreshes; new ones raise an in-app
/// alert (app open) or a notification (app in the background). No push server is involved.
@MainActor
@Observable
final class TeamStore {
    static let shared = TeamStore()
    static let refreshTaskID = "app.mixology.coach.team-refresh"

    struct Team: Codable, Equatable { var id: String; var code: String; var name: String }
    struct Me: Codable, Equatable { var name: String; var role: String }
    struct Member: Codable, Equatable, Identifiable {
        var id: String { name + (last_active_at ?? "") + role }
        var name: String
        var role: String
        var is_me: Bool?
        var last_active_at: String?
        var seen_latest: Bool?
    }
    struct State: Codable, Equatable {
        var team: Team?
        var me: Me?
        var members: [Member]?
        var changes: [TeamChange]?
    }

    private(set) var state = State()
    private(set) var loading = false
    var error: String?
    /// A change that just arrived while the app was open, shown as a banner.
    var banner: TeamChange?
    /// A change to open (from a tapped banner or notification).
    var opening: TeamChange?
    /// A code from a scanned QR or tapped invite link, waiting to prefill "Join".
    var joinCode: String?

    var team: Team? { state.team }
    var isLead: Bool { state.me?.role == "lead" }
    var members: [Member] { state.members ?? [] }
    var changes: [TeamChange] { state.changes ?? [] }
    var unseen: [TeamChange] { changes.filter { $0.seen_by_me != true } }
    /// The house book with the team's latest specs applied, or, off a team, your own edits.
    var drinks: [HouseDrink] {
        let book = HouseBook.effective(with: changes)
        return team == nil ? RecipeEdits.shared.apply(to: book) : book
    }
    /// Off a team anyone can edit their own book; on a team only a lead changes specs.
    var canEdit: Bool { team == nil || isLead }
    func drink(_ id: String) -> HouseDrink? { drinks.first { $0.id == id } }

    private let api = MixologyAPI()
    private let stateKey = "team.state.v1"
    private let alertedKey = "team.alerted.v1"
    static let alertsKey = "team.alertsOn"

    private init() {
        if let d = UserDefaults.standard.data(forKey: stateKey), let s = try? JSONDecoder().decode(State.self, from: d) {
            state = s
        }
    }

    private var memberName: String {
        let n = UserDefaults.standard.string(forKey: SettingsKey.name) ?? ""
        return n.isEmpty ? "Mixologist" : n
    }

    // MARK: - Actions

    func refresh(alerting: Bool = true) async {
        loading = true
        defer { loading = false }
        do {
            let s = try await api.call("team_state", as: State.self)
            apply(s, alerting: alerting)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func create(teamName: String) async {
        await run { try await self.api.call("team_create", ["team_name": teamName, "member_name": self.memberName], as: State.self) }
    }

    func join(code: String) async {
        guard let c = TeamCode.normalise(code) else { error = "Team codes look like BDH-7Q2."; return }
        await run { try await self.api.call("team_join", ["code": c, "member_name": self.memberName], as: State.self) }
    }

    func leave() async {
        await run { try await self.api.call("team_leave", as: State.self) }
    }

    /// Sends a changed spec to the team. Returns false (with `error` set) if it didn't go.
    func publish(drink: HouseDrink, spec: DrinkSpec, changes: [SpecChange], note: String) async -> Bool {
        do {
            let specJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(spec.cleaned))
            let list = try JSONSerialization.jsonObject(with: JSONEncoder().encode(changes))
            struct Reply: Decodable { var ok: Bool?; var version: Int? }
            _ = try await api.call("team_publish", ["drink_id": drink.id, "drink_name": drink.name, "note": note,
                                                    "spec": specJSON, "changes": list], as: Reply.self, timeout: 15)
            await refresh(alerting: false)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func markSeen(_ ids: [String]) {
        let todo = ids.filter { id in changes.contains { $0.id == id && $0.seen_by_me != true } }
        guard !todo.isEmpty else { return }
        // Show it as seen straight away; the server catches up.
        if var list = state.changes {
            for i in list.indices where todo.contains(list[i].id) {
                list[i].seen_by_me = true
                list[i].seen_count = (list[i].seen_count ?? 0) + 1
            }
            state.changes = list
            save()
        }
        Task {
            struct Reply: Decodable { var ok: Bool? }
            _ = try? await api.call("team_seen", ["change_ids": todo], as: Reply.self)
        }
    }

    private func run(_ op: @escaping () async throws -> State) async {
        loading = true
        defer { loading = false }
        do {
            apply(try await op(), alerting: false)
            error = nil
            if team != nil { await Self.requestAlertPermission() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Alerts

    private func apply(_ s: State, alerting: Bool) {
        state = s
        save()
        // Changes this install hasn't alerted about yet (never re-alert after a relaunch).
        var alerted = Set(UserDefaults.standard.stringArray(forKey: alertedKey) ?? [])
        let fresh = unseen.filter { $0.mine != true && !alerted.contains($0.id) }
        alerted.formUnion(changes.map(\.id))
        UserDefaults.standard.set(Array(alerted.suffix(400)), forKey: alertedKey)
        guard alerting, let newest = fresh.first, Self.alertsOn else { return }
        banner = newest
    }

    /// Background refresh: check the feed and post a notification for anything new.
    func backgroundRefresh() async {
        guard team != nil else { return }
        let before = Set(UserDefaults.standard.stringArray(forKey: alertedKey) ?? [])
        await refresh(alerting: false)
        let fresh = unseen.filter { $0.mine != true && !before.contains($0.id) }
        guard Self.alertsOn else { return }
        for c in fresh.prefix(3) { await Self.notify(c) }
        Self.scheduleRefresh()
    }

    static var alertsOn: Bool { UserDefaults.standard.object(forKey: alertsKey) as? Bool ?? true }

    static func requestAlertPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func notify(_ c: TeamChange) async {
        let content = UNMutableNotificationContent()
        // Reads like a message from the person who made the change.
        content.title = c.author_name
        content.subtitle = "Changed \(c.drink_name)"
        var body = c.summary
        if !c.note.isEmpty { body += " \u{201C}\(c.note)\u{201D}" }
        content.body = body
        content.sound = .default
        content.threadIdentifier = "team-changes"
        content.userInfo = ["change_id": c.id]
        // The drink's photo as the notification thumbnail.
        if let name = HouseBook.drink(c.drink_id)?.photo, let img = UIImage(named: name),
           let jpeg = img.jpegData(compressionQuality: 0.8) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("change-\(c.id).jpg")
            if (try? jpeg.write(to: file)) != nil,
               let a = try? UNNotificationAttachment(identifier: "drink", url: file, options: nil) {
                content.attachments = [a]
            }
        }
        let req = UNNotificationRequest(identifier: "change-" + c.id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }

    /// Asks iOS to wake the app in a while to check the feed. iOS decides the exact time.
    static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    /// Opens the change a notification was about.
    func open(changeID: String) async {
        if let c = changes.first(where: { $0.id == changeID }) { opening = c; return }
        await refresh(alerting: false)
        opening = changes.first { $0.id == changeID }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(state) { UserDefaults.standard.set(d, forKey: stateKey) }
    }
}
