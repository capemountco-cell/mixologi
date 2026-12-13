import Foundation

/// Photos for the built-in classics, made the same way as Bar Scan photos: the image model renders the
/// drink in the house-book style from house photos as references. The server keeps the first render of
/// each classic and hands that same photo to every phone, so each is only ever made once.
enum ClassicPhotos {
    /// Where the shared photo lives once it has been rendered.
    nonisolated static func url(for id: String) -> String {
        MixologyAPI.storageBase + "/classics/" + cacheKey(id) + ".jpg"
    }

    nonisolated static func cacheKey(_ id: String) -> String {
        "classic-" + id.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    /// The classic's photo: the copy on this phone, else the shared copy, else a new render.
    static func photo(for r: Recipe) async -> Data? {
        await Renderer.shared.photo(for: r)
    }

    /// One render at a time, and never two for the same drink.
    private actor Renderer {
        static let shared = Renderer()
        private var inFlight: [String: Task<Data?, Never>] = [:]
        private var chain: Task<Void, Never>?

        func photo(for r: Recipe) async -> Data? {
            if let t = inFlight[r.id] { return await t.value }
            let previous = chain
            let task = Task<Data?, Never> {
                await previous?.value
                return await ClassicPhotos.fetchOrRender(r)
            }
            inFlight[r.id] = task
            chain = Task { _ = await task.value }
            let data = await task.value
            inFlight[r.id] = nil
            return data
        }
    }

    private static func fetchOrRender(_ r: Recipe) async -> Data? {
        let file = "classic-\(r.id).jpg"
        if let d = DrinkPhotoStore.load(file) { return d }
        if let u = URL(string: url(for: r.id)), let got = try? await URLSession.shared.data(from: u),
           (got.1 as? HTTPURLResponse)?.statusCode == 200 {
            DrinkPhotoStore.save(got.0, for: "classic-\(r.id)")
            return got.0
        }
        let refs = await MainActor.run { BarScan.references(forGlass: r.glass).compactMap(BurstCamera.reference) }
        guard let made = try? await MixologyAPI().drinkImage(for: r, references: refs, cacheKey: cacheKey(r.id)) else { return nil }
        DrinkPhotoStore.save(made.jpeg, for: "classic-\(r.id)")
        return made.jpeg
    }
}
