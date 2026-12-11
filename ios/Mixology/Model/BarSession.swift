import Foundation
import SwiftData

/// A saved practice session (technique drills) or drink build (recipe).
@Model
final class BarSession {
    @Attribute(.unique) var id: UUID
    var modeRaw: String
    var refID: String
    var title: String
    var startedAt: Date
    var duration: Double
    var attemptsData: Data
    var targetAttempts: Int
    var completed: Bool
    var faultCounts: [String: Int]
    var coachRecap: String
    var synced: Bool

    init(id: UUID = UUID(), mode: SessionMode, refID: String, title: String, startedAt: Date, duration: Double,
         attempts: [AttemptRecord], targetAttempts: Int, completed: Bool, faultCounts: [String: Int],
         coachRecap: String = "", synced: Bool = false) {
        self.id = id
        self.modeRaw = mode.rawValue
        self.refID = refID
        self.title = title
        self.startedAt = startedAt
        self.duration = duration
        self.attemptsData = (try? JSONEncoder().encode(attempts)) ?? Data()
        self.targetAttempts = targetAttempts
        self.completed = completed
        self.faultCounts = faultCounts
        self.coachRecap = coachRecap
        self.synced = synced
    }

    var mode: SessionMode { SessionMode(rawValue: modeRaw) ?? .technique }
    var attempts: [AttemptRecord] { (try? JSONDecoder().decode([AttemptRecord].self, from: attemptsData)) ?? [] }

    var snapshot: SessionSnapshot {
        SessionSnapshot(id: id, mode: mode, refID: refID, title: title, startedAt: startedAt, duration: duration,
                        attempts: attempts, targetAttempts: targetAttempts, completed: completed, faultCounts: faultCounts)
    }

    var symbol: String {
        if mode == .recipe { return "wineglass.fill" }
        return TechniqueKind(rawValue: refID).map { TechniqueCatalog.spec($0).symbol } ?? "drop.fill"
    }
}

/// A recipe the user asked Hope to write, kept on the device.
@Model
final class SavedRecipe {
    @Attribute(.unique) var id: String
    var name: String
    var data: Data
    var createdAt: Date

    init(_ r: Recipe) {
        id = r.id
        name = r.name
        data = (try? JSONEncoder().encode(r)) ?? Data()
        createdAt = Date()
    }

    var recipe: Recipe? {
        guard var r = try? JSONDecoder().decode(Recipe.self, from: data) else { return nil }
        r.style = RecipeBook.cleanStyle(r.style) // older saves kept the "b7" escape
        return r
    }
}
