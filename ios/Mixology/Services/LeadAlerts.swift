import Foundation

/// Alerts only a lead gets, worked out by comparing one team check with the last:
/// someone saw your change, someone still hasn't (12 hours on), someone joined.
enum LeadAlerts {
    enum Kind: String, CaseIterable { case seen, behind, joined }

    struct Event: Equatable, Identifiable {
        var id: String
        var kind: Kind
        var title: String
        var body: String
        /// Whose face to show, and the change to open when tapped.
        var name: String?
        var photo: String?
        var changeID: String?
    }

    static let behindAfter: TimeInterval = 12 * 3600
    private static let behindDoneKey = "lead.behindAlerted.v1"

    static func key(_ k: Kind) -> String { "lead.alert." + k.rawValue }
    static func isOn(_ k: Kind) -> Bool { UserDefaults.standard.object(forKey: key(k)) as? Bool ?? true }

    /// Uses (and updates) the list of changes already alerted as "behind", kept on this phone.
    static func events(old: TeamStore.State, new: TeamStore.State, now: Date = Date()) -> [Event] {
        var done = Set(UserDefaults.standard.stringArray(forKey: behindDoneKey) ?? [])
        let out = events(old: old, new: new, now: now, behindDone: &done)
        UserDefaults.standard.set(Array(done.suffix(100)), forKey: behindDoneKey)
        return out
    }

    static func events(old: TeamStore.State, new: TeamStore.State, now: Date, behindDone: inout Set<String>) -> [Event] {
        guard new.me?.role == "lead", let team = new.team, old.team?.id == team.id, let oldMembers = old.members else { return [] }
        let members = new.members ?? []
        func id(_ m: TeamStore.Member) -> String { m.key ?? m.name }
        let before = Dictionary(oldMembers.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Event] = []

        let joined = members.filter { $0.is_me != true && before[id($0)] == nil }
        for m in joined {
            out.append(Event(id: "joined-\(team.id)-\(id(m))", kind: .joined, title: "Joined your team",
                             body: "\(m.name) joined \(team.name).", name: m.name, photo: m.photo_url))
        }

        if let c = new.changes?.first, c.mine == true {
            let others = members.filter { $0.is_me != true }
            if old.changes?.first?.id == c.id {
                let newly = others.filter { m in m.seen_latest == true && before[id(m)].map { $0.seen_latest != true } ?? false }
                if let first = newly.first {
                    let seen = others.filter { $0.seen_latest == true }.count
                    out.append(Event(id: "seen-\(c.id)-\(seen)", kind: .seen, title: "Seen your change",
                                     body: "\(TeamStore.names(newly.map(\.name))) saw your \(c.drink_name) change · \(seen) of \(others.count)",
                                     name: first.name, photo: first.photo_url, changeID: c.id))
                }
            }
            let behind = others.filter { $0.seen_latest != true }
            if !behind.isEmpty, now.timeIntervalSince(c.date) >= behindAfter, !behindDone.contains(c.id) {
                behindDone.insert(c.id)
                let verb = behind.count == 1 ? "hasn't" : "haven't"
                out.append(Event(id: "behind-\(c.id)", kind: .behind, title: "Not caught up",
                                 body: "\(TeamStore.names(behind.map(\.name))) \(verb) opened your \(c.drink_name) change yet. Open Tonight to remind them.",
                                 name: behind[0].name, photo: behind[0].photo_url, changeID: c.id))
            }
        }
        return out
    }
}
