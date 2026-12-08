import Foundation
import SwiftData

enum SettingsKey {
    static let name = "profile.name"
    static let heightCm = "profile.heightCm"
    static let voiceOn = "coach.voiceOn"
    static let aiCoach = "coach.aiOn"
    static let style = "coach.style"
    static let cloudBackup = "cloud.backup"
    static let onboarded = "app.onboarded"
    static let lastExercise = "train.lastExercise"
}

/// Backs sessions up to Supabase (through the Mixology edge function) and restores them.
@MainActor
enum CloudSync {
    static var enabled: Bool { UserDefaults.standard.object(forKey: SettingsKey.cloudBackup) as? Bool ?? true }

    static func pushPending(_ context: ModelContext, api: MixologyAPI = MixologyAPI()) async {
        guard enabled else { return }
        let pending = (try? context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { !$0.synced }))) ?? []
        guard !pending.isEmpty else { return }
        guard let saved = try? await api.sync(pending.map(\.snapshot)) else { return }
        let ids = Set(saved)
        for s in pending where ids.contains(s.id.uuidString) { s.synced = true }
        try? context.save()
    }

    /// Adds any backed-up sessions missing on this device. Returns how many were restored.
    static func restore(_ context: ModelContext, api: MixologyAPI = MixologyAPI()) async throws -> Int {
        let remote = try await api.listSessions()
        let local = Set(((try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []).map { $0.id.uuidString.lowercased() })
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        var added = 0
        for r in remote where !local.contains(r.id.lowercased()) {
            guard let id = UUID(uuidString: r.id) else { continue }
            let date = iso.date(from: r.started_at) ?? isoPlain.date(from: r.started_at) ?? Date()
            context.insert(WorkoutSession(id: id, exerciseID: r.exercise, startedAt: date, duration: Double(r.duration_s),
                                          repScores: r.rep_scores, targetReps: (r.target_reps ?? 0) > 0 ? r.target_reps! : r.reps, faultCounts: r.faults, synced: true))
            added += 1
        }
        try context.save()
        return added
    }
}
