import Foundation
import Security

/// Talks to the Mixology edge function on Supabase. No secret keys live in the app:
/// OpenAI and ElevenLabs are called server-side.
struct MixologyAPI {
    static let endpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/mixology-api")!

    var session: URLSession = .shared
    var deviceID: String = DeviceIdentity.id

    struct SpeechReply: Decodable {
        var text: String?
        var focus: String?
        var audio_mp3: String?
        var voice_error: String?
        var error: String?
        var audioData: Data? { audio_mp3.flatMap { Data(base64Encoded: $0) } }
    }

    struct RemoteSession: Codable {
        var id: String
        var exercise: String
        var started_at: String
        var duration_s: Int
        var reps: Int
        var avg_score: Int
        var best_score: Int
        var xp: Int
        var target_reps: Int?
        var rep_scores: [Int]
        var faults: [String: Int]
    }

    enum APIError: Error { case server(String), badResponse }

    func makeRequest(action: String, body: [String: Any], timeout: TimeInterval = 12) throws -> URLRequest {
        var payload = body
        payload["action"] = action
        payload["device_id"] = deviceID
        var req = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, as: T.Type) async throws -> T {
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw APIError.badResponse }
        if !(200..<300).contains(http.statusCode) {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError.server(msg ?? "HTTP \(http.statusCode)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func speak(_ text: String) async throws -> SpeechReply {
        try await send(makeRequest(action: "speak", body: ["text": text], timeout: 8), as: SpeechReply.self)
    }

    func coach(context: [String: Any], style: CoachStyle, voice: Bool) async throws -> SpeechReply {
        try await send(makeRequest(action: "coach", body: ["context": context, "style": style.rawValue, "voice": voice], timeout: 15),
                       as: SpeechReply.self)
    }

    func sync(_ sessions: [SessionSnapshot]) async throws -> [String] {
        struct Reply: Decodable { var saved: [String]? }
        let iso = ISO8601DateFormatter()
        let rows: [[String: Any]] = sessions.map { s in
            ["id": s.id.uuidString, "exercise": s.exerciseID, "started_at": iso.string(from: s.startedAt),
             "duration_s": Int(s.duration.rounded()), "reps": s.reps, "avg_score": s.avgScore, "best_score": s.bestScore,
             "xp": XP.forSession(s), "rep_scores": s.repScores, "faults": s.faultCounts, "target": s.targetReps]
        }
        let reply = try await send(makeRequest(action: "sync_sessions", body: ["sessions": rows]), as: Reply.self)
        return reply.saved ?? []
    }

    func listSessions() async throws -> [RemoteSession] {
        struct Reply: Decodable { var sessions: [RemoteSession] }
        return try await send(makeRequest(action: "list_sessions", body: [:]), as: Reply.self).sessions
    }
}

/// A random per-install id kept in the keychain so cloud backups survive a reinstall.
enum DeviceIdentity {
    private static let service = "app.mixology.device"
    private static let account = "device-id"

    static let id: String = {
        if let existing = read() { return existing }
        let new = UUID().uuidString
        save(new)
        return new
    }()

    private static func read() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else {
            return UserDefaults.standard.string(forKey: "mixology.deviceID")
        }
        return String(data: d, encoding: .utf8)
    }

    private static func save(_ v: String) {
        UserDefaults.standard.set(v, forKey: "mixology.deviceID")
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(v.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(q as CFDictionary, nil)
    }
}
