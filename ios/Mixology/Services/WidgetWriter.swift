import Foundation
import UIKit
import WidgetKit

/// Keeps the widgets' copy of tonight's state (in the shared App Group) up to date, and writes the
/// small face and drink pictures they show. Only reloads widgets when something actually changed.
@MainActor
enum WidgetWriter {
    private static var pending = false

    /// Coalesces bursts (several photos landing at once) into one write.
    static func setNeedsUpdate() {
        guard !pending else { return }
        pending = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            pending = false
            update()
        }
    }

    static func update() {
        guard SharedStore.folder != nil else { return }
        let team = TeamStore.shared
        let memory = MemoryStore.shared
        let drinks = team.drinks
        var s = WidgetSnapshot()
        s.lead = AppMode.current == .lead
        s.teamName = team.team?.name
        s.memorised = memory.memorised
        s.total = memory.ids.count
        s.due = memory.due.count

        let next = memory.due.first.flatMap(team.drink)
            ?? drinks.min { memory.deck.strength($0.id) < memory.deck.strength($1.id) }
        s.nextDrink = next?.name
        s.nextDrinkPhoto = next?.photo.flatMap(drinkFile)

        let others = team.members.filter { $0.is_me != true }
        let change = s.lead ? team.myLatest : team.unseen.first { $0.mine != true }
        if let c = change {
            let latest = team.changes.first?.id == c.id
            s.change = .init(id: c.id, drink: c.drink_name, author: c.author_name, summary: c.summary, note: c.note,
                             authorFace: faceFile(name: c.author_name, image: c.authorImage),
                             drinkPhoto: HouseBook.drink(c.drink_id)?.photo.flatMap(drinkFile),
                             mine: c.mine == true,
                             seen: latest ? others.filter { $0.seen_latest == true }.count : min(others.count, c.seen_count ?? 0),
                             total: others.count, date: c.date)
        }
        s.team = others.prefix(8).map { m in
            .init(id: m.id, name: m.name, face: faceFile(name: m.name, image: m.photo),
                  seen: m.seen_latest == true, memorised: m.memorised, total: m.deck_total)
        }
        if SharedStore.save(s) { WidgetCenter.shared.reloadAllTimelines() }
    }

    private static func faceFile(name: String, image: UIImage?) -> String? {
        guard let image, let jpeg = ProfilePhoto.squared(image, side: 120).jpegData(compressionQuality: 0.8) else { return nil }
        let file = "face-" + TeamStore.fingerprint(Data(name.utf8)) + ".jpg"
        SharedStore.write(jpeg, as: file)
        return file
    }

    private static var drinkFiles: Set<String> = []
    private static func drinkFile(_ asset: String) -> String? {
        let file = asset + ".jpg"
        if drinkFiles.contains(file) { return file }
        guard let img = UIImage(named: asset), let jpeg = ProfilePhoto.squared(img, side: 360).jpegData(compressionQuality: 0.8) else { return nil }
        SharedStore.write(jpeg, as: file)
        drinkFiles.insert(file)
        return file
    }
}
