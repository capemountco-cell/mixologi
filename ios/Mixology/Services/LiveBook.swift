import Foundation
import Observation

/// House-book fixes published on the server: each drink id maps to a full spec that replaces the
/// printed one. Fetched when the app opens and in background refreshes, cached for offline use,
/// so recipe updates reach every phone without a new app build. A team lead's own published
/// changes still sit on top.
@MainActor
@Observable
final class LiveBook {
    static let shared = LiveBook()
    private static let key = "houseBook.live.v1"

    private(set) var version = 0
    private(set) var specs: [String: DrinkSpec] = [:]

    struct Payload: Decodable {
        var version: Int
        var specs: [String: DrinkSpec]

        enum CodingKeys: String, CodingKey { case version, specs }
        init(version: Int, specs: [String: DrinkSpec]) { self.version = version; self.specs = specs }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = (try? c.decode(Int.self, forKey: .version)) ?? 0
            // One malformed drink shouldn't hide the rest.
            let raw = (try? c.decode([String: Lenient].self, forKey: .specs)) ?? [:]
            specs = raw.compactMapValues(\.spec)
        }
    }
    private struct Lenient: Decodable {
        var spec: DrinkSpec?
        init(from decoder: Decoder) throws { spec = try? DrinkSpec(from: decoder) }
    }
    private struct Cache: Codable { var version: Int; var specs: [String: DrinkSpec] }

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let c = try? JSONDecoder().decode(Cache.self, from: d) {
            version = c.version
            specs = c.specs
        }
    }

    func refresh() async {
        guard let p = try? await MixologyAPI().call("house_book", as: Payload.self, timeout: 10) else { return }
        guard p.version != version || p.specs != specs else { return }
        version = p.version
        specs = p.specs
        if let d = try? JSONEncoder().encode(Cache(version: version, specs: specs)) { UserDefaults.standard.set(d, forKey: Self.key) }
        WidgetWriter.setNeedsUpdate()
    }

    func apply(to book: [HouseDrink]) -> [HouseDrink] {
        specs.isEmpty ? book : book.map { d in specs[d.id].map { d.applying($0.cleaned) } ?? d }
    }
}
