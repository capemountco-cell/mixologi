import Foundation
import Observation

/// Shake School: lesson progress (stars, XP, streak) on the device, and the Seedance lesson clips from the server,
/// downloaded once and kept for offline looping.
@MainActor
@Observable
final class ShakeSchoolStore {
    static let shared = ShakeSchoolStore()

    struct Clip: Codable, Equatable {
        var lesson_id: String
        var status: String
        var video_url: String?
        var approved: Bool?
        var error: String?
        var updated_at: String?

        var isRendering: Bool { status == "starting" || status == "processing" }
        var isReady: Bool { status == "ready" && video_url != nil }
    }
    private struct ClipsReply: Decodable { var lead: Bool?; var can_generate: Bool?; var clips: [Clip] }
    private struct OK: Decodable { var ok: Bool?; var error: String? }

    private(set) var progress: ShakeProgress
    private(set) var clips: [String: Clip] = [:]
    private(set) var canGenerate = false
    /// Team leads also see clips that are waiting for approval.
    private(set) var isLead = UserDefaults.standard.bool(forKey: "shake.lead")
    private(set) var localVideos: [String: URL] = [:]
    var error: String?

    private let api = MixologyAPI()
    private let progressKey = "shake.progress.v1"
    private let clipsKey = "shake.clips.v1"
    private let videoDir: URL
    private var downloading: Set<String> = []

    init() {
        progress = (UserDefaults.standard.data(forKey: progressKey)).flatMap { try? JSONDecoder().decode(ShakeProgress.self, from: $0) } ?? ShakeProgress()
        if let d = UserDefaults.standard.data(forKey: clipsKey), let c = try? JSONDecoder().decode([String: Clip].self, from: d) { clips = c }
        videoDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("shake-school", isDirectory: true)
        try? FileManager.default.createDirectory(at: videoDir, withIntermediateDirectories: true)
        for (id, clip) in clips { if let f = file(for: clip), FileManager.default.fileExists(atPath: f.path) { localVideos[id] = f } }
    }

    // MARK: Progress

    @discardableResult
    func record(_ lesson: ShakeLesson, stars: Int) -> ShakeReward {
        let r = progress.record(lesson, stars: stars)
        if let d = try? JSONEncoder().encode(progress) { UserDefaults.standard.set(d, forKey: progressKey) }
        return r
    }

    // MARK: Clips

    /// A playable video for the lesson: the downloaded file, or the remote URL while it downloads.
    func video(for lessonID: String) -> URL? {
        guard let clip = clips[lessonID], clip.isReady, clip.approved == true || isLead else { return nil }
        if let f = localVideos[lessonID] { return f }
        return clip.video_url.flatMap(URL.init(string:))
    }

    func refresh() async {
        do {
            let r = try await api.call("shake_clips", [:], as: ClipsReply.self, timeout: 25)
            canGenerate = r.can_generate ?? false
            isLead = r.lead ?? false
            UserDefaults.standard.set(isLead, forKey: "shake.lead")
            clips = Dictionary(r.clips.map { ($0.lesson_id, $0) }, uniquingKeysWith: { a, _ in a })
            if let d = try? JSONEncoder().encode(clips) { UserDefaults.standard.set(d, forKey: clipsKey) }
            for clip in clips.values where clip.isReady && (clip.approved == true || isLead) { await download(clip) }
            error = nil
        } catch {
            self.error = "Couldn't reach the lesson videos. Lessons still work without them."
        }
    }

    /// Team leads: render (or re-render) a lesson clip with Seedance.
    /// Drink tutorial steps pass `extra` (DrinkTutorial.renderFields) so the server can write the overhead shot.
    func generate(_ lessonID: String, note: String = "", extra: [String: Any] = [:]) async {
        var body: [String: Any] = ["lesson_id": lessonID, "note": note]
        body.merge(extra) { a, _ in a }
        do {
            let r = try await api.call("shake_generate", body, as: OK.self, timeout: 40)
            if let e = r.error { error = Self.message(e) } else { error = nil }
        } catch MixologyAPI.APIError.server(let msg) {
            error = Self.message(msg)
        } catch {
            self.error = "Couldn't start the render. Try again."
        }
        await refresh()
    }

    func approve(_ lessonID: String, _ approved: Bool) async {
        _ = try? await api.call("shake_approve", ["lesson_id": lessonID, "approved": approved], as: OK.self)
        await refresh()
    }

    private static func message(_ code: String) -> String {
        switch code {
        case let c where c.contains("lead_only"): return "Only a team lead can render lesson videos."
        case let c where c.contains("daily_render_limit"): return "That's today's render limit. Try again tomorrow."
        case let c where c.contains("already_rendering"): return "That lesson is already rendering."
        case let c where c.contains("replicate_not_configured"): return "Video rendering isn't set up on the server."
        case let c where c.contains("replicate_error"): return "The video service refused the render. Check the Replicate account has credit, then try again."
        default: return "The render didn't start. Try again."
        }
    }

    private func file(for clip: Clip) -> URL? {
        guard let s = clip.video_url, let u = URL(string: s) else { return nil }
        return videoDir.appendingPathComponent(u.lastPathComponent)
    }

    private func download(_ clip: Clip) async {
        guard let remote = clip.video_url.flatMap(URL.init(string:)), let dest = file(for: clip) else { return }
        if FileManager.default.fileExists(atPath: dest.path) { localVideos[clip.lesson_id] = dest; return }
        guard !downloading.contains(clip.lesson_id) else { return }
        downloading.insert(clip.lesson_id)
        defer { downloading.remove(clip.lesson_id) }
        guard let (tmp, resp) = try? await URLSession.shared.download(from: remote),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        // Drop the older render of this lesson.
        if let old = localVideos[clip.lesson_id], old != dest { try? FileManager.default.removeItem(at: old) }
        try? FileManager.default.removeItem(at: dest)
        if (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil { localVideos[clip.lesson_id] = dest }
    }
}
