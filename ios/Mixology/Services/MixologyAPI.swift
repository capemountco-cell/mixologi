import Foundation
import Security

/// Talks to the Mixology edge function on Supabase. No secret keys live in the app:
/// OpenAI and ElevenLabs are called server-side.
struct MixologyAPI {
    static let endpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/mixology-api")!
    /// Public photos the server keeps (lesson clips, drink photos).
    static let storageBase = "https://qxicmbqqyedtggaowvrr.supabase.co/storage/v1/object/public/mixology-shake"

    var session: URLSession = .shared
    var deviceID: String = DeviceIdentity.id

    struct WordTime: Codable, Equatable {
        var w: String
        var s: Double
    }

    struct SpeechReply: Decodable {
        var text: String?
        var focus: String?
        var audio_mp3: String?
        var words: [WordTime]?
        var voice_error: String?
        var error: String?
        var audioData: Data? { audio_mp3.flatMap { Data(base64Encoded: $0) } }
    }

    struct RemoteSession: Codable {
        var id: String
        var exercise: String
        var mode: String?
        var title: String?
        var started_at: String
        var duration_s: Int
        var target_reps: Int?
        var completed: Bool?
        var attempts: [AttemptRecord]?
        var faults: [String: Int]?
    }

    enum APIError: LocalizedError {
        case server(String), badResponse
        var errorDescription: String? {
            switch self {
            case .server(let m): return m
            case .badResponse: return "No response from the server."
            }
        }
    }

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
            let attempts: [[String: Any]] = s.attempts.map { ["kind": $0.kind.rawValue, "score": $0.score, "values": $0.values] }
            return ["id": s.id.uuidString, "exercise": s.refID, "mode": s.mode.rawValue, "title": s.title,
                    "started_at": iso.string(from: s.startedAt), "duration_s": Int(s.duration.rounded()),
                    "reps": s.attempts.count, "avg_score": s.avgScore, "best_score": s.bestScore, "xp": XP.forSession(s),
                    "rep_scores": s.scores, "faults": s.faultCounts, "target": s.targetAttempts,
                    "completed": s.completed, "attempts": attempts]
        }
        let reply = try await send(makeRequest(action: "sync_sessions", body: ["sessions": rows]), as: Reply.self)
        return reply.saved ?? []
    }

    /// Asks Hope (OpenAI, server-side) to write a recipe the camera can coach.
    func recipe(request: String) async throws -> Recipe {
        let req = try makeRequest(action: "recipe", body: ["request": request], timeout: 30)
        let (data, resp) = try await session.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.server(obj["error"] as? String ?? "Hope couldn't write that one")
        }
        guard let r = obj["recipe"] as? [String: Any], let recipe = RecipeBook.fromAI(r) else {
            throw APIError.server("That recipe didn't come back in a shape I can coach. Try rephrasing.")
        }
        return recipe
    }

    // MARK: Bar Scan

    /// Hope lists the ingredients she can see in a batch of photos (JPEG data, already downscaled).
    func scanIngredients(photos: [Data], known: [String]) async throws -> [ScannedIngredient] {
        struct Reply: Decodable { var ingredients: [ScannedIngredient] }
        let body: [String: Any] = ["photos": photos.map { $0.base64EncodedString() }, "known": known]
        return try await send(makeRequest(action: "scan_ingredients", body: body, timeout: 60), as: Reply.self).ingredients
    }

    /// Hope invents `count` different original drinks from what's on hand.
    func pantryRecipes(ingredients: [String], request: String, avoid: [String], count: Int = 3) async throws -> [Recipe] {
        let req = try makeRequest(action: "pantry_recipe",
                                  body: ["ingredients": ingredients, "request": request, "avoid": avoid, "count": count], timeout: 60)
        let (data, resp) = try await session.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.server(obj["error"] as? String ?? "Hope couldn't come up with a drink right now.")
        }
        let raw = (obj["recipes"] as? [[String: Any]]) ?? [obj["recipe"] as? [String: Any]].compactMap { $0 }
        let recipes = raw.compactMap(RecipeBook.fromAI).map { r -> Recipe in
            var r = GlassGuide.apply(r)
            r.origin = Recipe.barScanOrigin
            return r
        }
        guard !recipes.isEmpty else {
            throw APIError.server("Those drinks didn't come back in a shape I can coach. Try again.")
        }
        return recipes
    }

    /// Renders the drink's photo in the house-book style. `references` are JPEGs of house photos.
    /// `restore`: the drink is saved but lost its photo; the server returns one it already has for it, if any.
    func drinkImage(for r: Recipe, references: [Data], restore: Bool = false, cacheKey: String? = nil) async throws -> (jpeg: Data, url: String?) {
        struct Reply: Decodable { var jpeg_base64: String; var url: String? }
        let pours = r.steps.filter { $0.kind == .pour }.map(\.ingredient)
        let pick = GlassGuide.recommend(r)
        var body: [String: Any] = ["name": r.name, "glass": pick.glass.name, "garnish": r.garnish, "look": r.look ?? r.style,
                                   "ice": pick.ice.rawValue, "fill": pick.fillPhrase,
                                   "ingredients": pours, "references": references.map { $0.base64EncodedString() },
                                   "restore": restore]
        if let cacheKey { body["cache_key"] = cacheKey }
        let reply = try await send(makeRequest(action: "drink_image", body: body, timeout: 150), as: Reply.self)
        guard let data = Data(base64Encoded: reply.jpeg_base64) else { throw APIError.badResponse }
        return (data, reply.url)
    }

    /// Any action that answers JSON, decoded as `T`. Server errors come back as readable messages.
    func call<T: Decodable>(_ action: String, _ body: [String: Any] = [:], as type: T.Type, timeout: TimeInterval = 12) async throws -> T {
        try await send(makeRequest(action: action, body: body, timeout: timeout), as: T.self)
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
