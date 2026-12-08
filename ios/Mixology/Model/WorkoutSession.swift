import Foundation
import SwiftData

@Model
final class WorkoutSession {
    @Attribute(.unique) var id: UUID
    var exerciseID: String
    var startedAt: Date
    var duration: Double
    var repScores: [Int]
    var targetReps: Int
    var faultCounts: [String: Int]
    var coachRecap: String
    var synced: Bool

    init(id: UUID = UUID(), exerciseID: String, startedAt: Date, duration: Double, repScores: [Int], targetReps: Int,
         faultCounts: [String: Int], coachRecap: String = "", synced: Bool = false) {
        self.id = id
        self.exerciseID = exerciseID
        self.startedAt = startedAt
        self.duration = duration
        self.repScores = repScores
        self.targetReps = targetReps
        self.faultCounts = faultCounts
        self.coachRecap = coachRecap
        self.synced = synced
    }

    var snapshot: SessionSnapshot {
        SessionSnapshot(id: id, exerciseID: exerciseID, startedAt: startedAt, duration: duration,
                        repScores: repScores, targetReps: targetReps, faultCounts: faultCounts)
    }

    var exercise: ExerciseSpec? { ExerciseCatalog.by(id: exerciseID) }
}
