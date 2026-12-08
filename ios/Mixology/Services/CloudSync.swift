import Foundation
import SwiftData

enum SettingsKey {
    static let name = "profile.name"
    static let heightCm = "profile.heightCm"
    static let handedness = "profile.handedness"
    static let flowMlPerSec = "bar.flowMlPerSec"
    static let voiceOn = "coach.voiceOn"
    static let aiCoach = "coach.aiOn"
    static let style = "coach.style"
    static let cloudBackup = "cloud.backup"
    static let onboarded = "app.onboarded.bar"
}

/// A standard metal pourer runs roughly 20 ml per second inverted (a brisk 4-count gives about 30 ml). Users calibrate in Profile.
enum BarDefaults {
    static let flowMlPerSec = 20.0
    static let heightCm = 172.0
}

/// Backs sessions up to Supabase (through the Mixology edge function) and restores them.
@MainActor
enum CloudSync {
    static var enabled: Bool { UserDefaults.standard.object(forKey: SettingsKey.cloudBackup) as? Bool ?? true }

    static func pushPending(_ context: ModelContext, api: MixologyAPI = MixologyAPI()) async {
        guard enabled else { return }
        let pending = (try? context.fetch(FetchDescriptor<BarSession>(predicate: #Predicate { !$0.synced }))) ?? []
        guard !pending.isEmpty else { return }
        guard let saved = try? await api.sync(pending.map(\.snapshot)) else { return }
        let ids = Set(saved.map { $0.lowercased() })
        for s in pending where ids.contains(s.id.uuidString.lowercased()) { s.synced = true }
        try? context.save()
    }

    /// Adds any backed-up sessions missing on this device. Returns how many were restored.
    static func restore(_ context: ModelContext, api: MixologyAPI = MixologyAPI()) async throws -> Int {
        let remote = try await api.listSessions()
        let local = Set(((try? context.fetch(FetchDescriptor<BarSession>())) ?? []).map { $0.id.uuidString.lowercased() })
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        var added = 0
        for r in remote where !local.contains(r.id.lowercased()) {
            guard let id = UUID(uuidString: r.id), let attempts = r.attempts, !attempts.isEmpty else { continue }
            let date = iso.date(from: r.started_at) ?? isoPlain.date(from: r.started_at) ?? Date()
            let mode = SessionMode(rawValue: r.mode ?? "") ?? .technique
            context.insert(BarSession(id: id, mode: mode, refID: r.exercise, title: r.title ?? r.exercise.capitalized,
                                      startedAt: date, duration: Double(r.duration_s), attempts: attempts,
                                      targetAttempts: r.target_reps ?? attempts.count, completed: r.completed ?? true,
                                      faultCounts: r.faults ?? [:], synced: true))
            added += 1
        }
        try context.save()
        return added
    }
}
