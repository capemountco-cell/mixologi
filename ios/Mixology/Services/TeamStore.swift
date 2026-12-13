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
        var id: String { key ?? (name + role) }
        /// An opaque id for this teammate (never a device id); used to remind someone.
        var key: String?
        var name: String
        var role: String
        var is_me: Bool?
        var last_active_at: String?
        var joined_at: String?
        var seen_latest: Bool?
        var photo_url: String?
        /// House drinks memorised, out of `deck_total`, as their phone last reported.
        var memorised: Int?
        var deck_total: Int?
        var progress_at: String?

        var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
        /// 0...1, or nil before their phone has reported.
        var progress: Double? {
            guard let m = memorised, let t = deck_total, t > 0 else { return nil }
            return min(1, Double(m) / Double(t))
        }
    }
    /// A lead's nudge to read the latest change, handed over once by the server.
    struct Reminder: Codable, Equatable, Identifiable {
        var id: String
        var from_name: String
        var from_photo: String?
        var drink_name: String
        var change_id: String?
        var created_at: String?
    }
    struct State: Codable, Equatable {
        var team: Team?
        var me: Me?
        var members: [Member]?
        var changes: [TeamChange]?
        var reminders: [Reminder]?
    }
    /// A short message shown over the app for a moment ("Reminded Liam & Jordan").
    struct Toast: Equatable, Identifiable {
        let id = UUID()
        var text: String
        var name: String?
        var photo: String?
        var changeID: String?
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
    var toast: Toast?
    /// Set by the "Change a spec" widget: Tonight opens the drink picker.
    var wantsChangeSpec = false

    var team: Team? { state.team }
    var isLead: Bool { state.me?.role == "lead" }
    var members: [Member] { state.members ?? [] }
    var changes: [TeamChange] { state.changes ?? [] }
    var unseen: [TeamChange] { changes.filter { $0.seen_by_me != true } }
    /// The house book with the team's latest specs applied, or, off a team, your own edits.
    var drinks: [HouseDrink] {
        let book = HouseBook.effective(with: changes, book: LiveBook.shared.apply(to: HouseBook.drinks))
        return team == nil ? RecipeEdits.shared.apply(to: book) : book
    }
    /// Your newest change, and the teammates who haven't opened it (only while it's the newest change).
    var myLatest: TeamChange? { changes.first(where: { $0.mine == true }) }
    var notSeenMyLatest: [Member] {
        guard let c = myLatest, changes.first?.id == c.id else { return [] }
        return members.filter { $0.is_me != true && $0.seen_latest != true }
    }
    func member(named name: String) -> Member? { members.first { $0.name == name } }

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
        guard team != nil else { return }
        // Photo and progress go up in the background: nothing should wait on them.
        Task {
            await syncPhoto()
            await reportProgress()
        }
    }

    // MARK: - Photo and study progress

    private let photoSentKey = "team.photo.sent.v1"
    private let progressSentKey = "team.progress.sent.v1"

    /// Sends your profile photo to the team when it changed (or removes it). Safe to call often.
    func syncPhoto() async {
        guard let team else { return }
        let jpeg = ProfilePhoto.shared.image.flatMap { ProfilePhoto.squared($0, side: 320).jpegData(compressionQuality: 0.8) }
        let mark = team.id + ":" + (jpeg.map(Self.fingerprint) ?? "none")
        let me = members.first { $0.is_me == true }
        let serverHasPhoto = me?.photo_url != nil
        let sent = UserDefaults.standard.string(forKey: photoSentKey)
        if sent == mark && serverHasPhoto == (jpeg != nil) { return }
        if jpeg == nil && !serverHasPhoto { UserDefaults.standard.set(mark, forKey: photoSentKey); return }
        struct Reply: Decodable { var ok: Bool?; var photo_url: String? }
        do {
            var body: [String: Any] = ["remove": true]
            if let jpeg { body = ["photo_b64": jpeg.base64EncodedString()] }
            let r = try await api.call("team_photo", body, as: Reply.self, timeout: 20)
            UserDefaults.standard.set(mark, forKey: photoSentKey)
            if var list = state.members, let i = list.firstIndex(where: { $0.is_me == true }) {
                list[i].photo_url = r.photo_url
                state.members = list
                save()
            }
        } catch {
            // Older server or no network: try again on the next refresh.
        }
    }

    /// Tells the team how much of the house book you know, at most every few hours unless it changed.
    func reportProgress() async {
        guard let team else { return }
        let memory = MemoryStore.shared
        let mark = "\(team.id):\(memory.memorised)/\(memory.ids.count)"
        let last = UserDefaults.standard.dictionary(forKey: progressSentKey)
        if last?["mark"] as? String == mark,
           let at = last?["at"] as? Double, Date().timeIntervalSince1970 - at < 6 * 3600 { return }
        struct Reply: Decodable { var ok: Bool? }
        if (try? await api.call("team_progress", ["memorised": memory.memorised, "total": memory.ids.count], as: Reply.self)) != nil {
            UserDefaults.standard.set(["mark": mark, "at": Date().timeIntervalSince1970], forKey: progressSentKey)
        }
    }

    // MARK: - Remind

    /// Leads: nudges everyone who hasn't opened your newest change (or just `keys`).
    /// Their phones show it as a notification from you on their next check.
    @discardableResult
    func remind(keys: [String]? = nil) async -> Bool {
        let targets = notSeenMyLatest.filter { m in
            guard let keys else { return true }
            guard let key = m.key else { return false }
            return keys.contains(key)
        }
        struct Reply: Decodable { var ok: Bool?; var sent: Int? }
        do {
            var body: [String: Any] = [:]
            if let keys { body["member_keys"] = keys }
            let r = try await api.call("team_remind", body, as: Reply.self)
            let n = r.sent ?? targets.count
            toast = Toast(text: n == 0 ? "Everyone has seen it" : "Reminded " + Self.names(targets.map(\.name), count: n))
            return true
        } catch {
            toast = Toast(text: error.localizedDescription)
            return false
        }
    }

    /// A hash that stays the same across launches (Swift's `hashValue` doesn't).
    nonisolated static func fingerprint(_ d: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in d { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 36) + "-\(d.count)"
    }

    nonisolated static func names(_ list: [String], count: Int? = nil) -> String {
        let first = list.map { $0.split(separator: " ").first.map(String.init) ?? $0 }
        let n = count ?? first.count
        if n != first.count || n > 2 { return "\(n) \(n == 1 ? "person" : "people")" }
        return first.joined(separator: " & ")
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
            if team != nil {
                await Self.requestAlertPermission()
                await syncPhoto()
                await reportProgress()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Alerts

    private func apply(_ s: State, alerting: Bool) {
        let old = state
        state = s
        // Reminders are handed over once by the server; keep them only until they've been shown.
        pendingReminders += s.reminders ?? []
        state.reminders = nil
        pendingLeadEvents += LeadAlerts.events(old: old, new: state)
        save()
        WidgetWriter.update()
        if alerting { showPendingInApp() }
        // Changes this install hasn't alerted about yet (never re-alert after a relaunch).
        var alerted = Set(UserDefaults.standard.stringArray(forKey: alertedKey) ?? [])
        let fresh = unseen.filter { $0.mine != true && !alerted.contains($0.id) }
        alerted.formUnion(changes.map(\.id))
        UserDefaults.standard.set(Array(alerted.suffix(400)), forKey: alertedKey)
        guard alerting, let newest = fresh.first, Self.alertsOn else { return }
        banner = newest
    }

    private var pendingReminders: [Reminder] = []
    private var pendingLeadEvents: [LeadAlerts.Event] = []

    /// App open: reminders and lead alerts show as a toast over the app.
    func showPendingInApp() {
        if let r = pendingReminders.last {
            toast = Toast(text: "\(r.from_name.split(separator: " ").first.map(String.init) ?? r.from_name): have a look at the new \(r.drink_name) spec",
                          name: r.from_name, photo: r.from_photo, changeID: r.change_id)
        } else if let e = pendingLeadEvents.last(where: { LeadAlerts.isOn($0.kind) }) {
            toast = Toast(text: e.body, name: e.name, photo: e.photo, changeID: e.changeID)
        }
        pendingReminders = []
        pendingLeadEvents = []
    }

    /// Background refresh: check the feed and post a notification for anything new.
    func backgroundRefresh() async {
        await LiveBook.shared.refresh()
        guard team != nil else { return }
        let before = Set(UserDefaults.standard.stringArray(forKey: alertedKey) ?? [])
        await refresh(alerting: false)
        let fresh = unseen.filter { $0.mine != true && !before.contains($0.id) }
        let reminders = pendingReminders, events = pendingLeadEvents.filter { LeadAlerts.isOn($0.kind) }
        pendingReminders = []
        pendingLeadEvents = []
        Self.scheduleRefresh()
        if Self.alertsOn {
            for c in fresh.prefix(3) { await Self.notify(c) }
            for r in reminders.suffix(2) {
                await Notifier.post(id: "remind-" + r.id, sender: r.from_name, senderPhoto: r.from_photo,
                                    subtitle: "Reminder", body: "Have a look at the new \(r.drink_name) spec before service.",
                                    thread: "team-changes", userInfo: r.change_id.map { ["change_id": $0] } ?? [:])
            }
        }
        for e in events.suffix(3) {
            await Notifier.post(id: e.id, sender: e.name ?? (team?.name ?? "Mixology"), senderPhoto: e.photo,
                                subtitle: e.title, body: e.body, thread: "team-lead",
                                userInfo: e.changeID.map { ["change_id": $0] } ?? [:])
        }
    }

    static var alertsOn: Bool { UserDefaults.standard.object(forKey: alertsKey) as? Bool ?? true }

    static func requestAlertPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func notify(_ c: TeamChange) async {
        var body = c.summary
        if !c.note.isEmpty { body += " \u{201C}\(c.note)\u{201D}" }
        // Reads like a message from the person who made the change, with their face where iOS allows it.
        await Notifier.post(id: "change-" + c.id, sender: c.author_name, senderPhoto: c.author_photo,
                            subtitle: "Changed \(c.drink_name)", body: body, thread: "team-changes",
                            userInfo: ["change_id": c.id], drinkPhoto: HouseBook.drink(c.drink_id)?.photo)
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
