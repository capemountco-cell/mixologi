import SwiftUI
import UIKit
import Observation

/// Teammates' photos, downloaded once from the team server and kept in Caches.
/// Reading `image(for:)` starts a download the first time; views update when it lands.
@MainActor
@Observable
final class PhotoCache {
    static let shared = PhotoCache()

    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var failed: Set<String> = []

    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("faces", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func file(for url: String) -> URL {
        var h: UInt64 = 0xcbf29ce484222325
        for b in url.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return dir.appendingPathComponent(String(h, radix: 36) + ".jpg")
    }

    func image(for url: String?) -> UIImage? {
        guard let url, !url.isEmpty else { return nil }
        if let i = images[url] { return i }
        if !loading.contains(url), !failed.contains(url) {
            loading.insert(url)
            Task { _ = await self.data(for: url) }
        }
        return nil
    }

    /// The photo's JPEG bytes, from disk or the network. Nil if it can't be fetched.
    func data(for url: String) async -> Data? {
        let file = Self.file(for: url)
        if let d = try? Data(contentsOf: file), let img = UIImage(data: d) {
            if images[url] == nil { images[url] = img }
            loading.remove(url)
            return d
        }
        defer { loading.remove(url) }
        guard let u = URL(string: url), u.scheme == "https",
              let res = try? await URLSession.shared.data(from: u),
              (res.1 as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: res.0) else {
            failed.insert(url)
            return nil
        }
        try? res.0.write(to: file, options: .atomic)
        images[url] = img
        WidgetWriter.setNeedsUpdate()
        return res.0
    }
}

extension TeamStore.Member {
    /// Your own photo from this phone; a teammate's from the team server once they've set one.
    @MainActor var photo: UIImage? {
        if is_me == true, let mine = ProfilePhoto.shared.image { return mine }
        return PhotoCache.shared.image(for: photo_url)
    }
}

extension TeamChange {
    /// The face of whoever made the change.
    @MainActor var authorImage: UIImage? {
        if mine == true, let mine = ProfilePhoto.shared.image { return mine }
        return PhotoCache.shared.image(for: author_photo)
    }
}
