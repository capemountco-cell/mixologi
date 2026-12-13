import SwiftUI
import UIKit
import Observation

/// Your profile photo, kept on this phone as a small square JPEG. It is shown on Me, on Tonight
/// and on every spec change you make from this phone.
@MainActor
@Observable
final class ProfilePhoto {
    static let shared = ProfilePhoto()

    private(set) var image: UIImage?

    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profile-photo.jpg")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.file) { image = UIImage(data: data) }
    }

    /// Crops to a centred square, scales to 512 px and saves.
    func set(_ data: Data) {
        guard let source = UIImage(data: data) else { return }
        let square = Self.squared(source, side: 512)
        guard let jpeg = square.jpegData(compressionQuality: 0.85) else { return }
        try? jpeg.write(to: Self.file, options: .atomic)
        image = square
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.file)
        image = nil
    }

    static func squared(_ image: UIImage, side: CGFloat) -> UIImage {
        let w = image.size.width, h = image.size.height
        let m = min(w, h)
        let scale = side / max(m, 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: -(w - m) / 2 * scale, y: -(h - m) / 2 * scale, width: w * scale, height: h * scale))
        }
    }
}

/// A round photo of a person, or their initial when there is no photo yet.
/// `seen: false` draws the dashed, dimmed look for someone who hasn't caught up.
struct Avatar: View {
    var name: String
    var image: UIImage? = nil
    var size: CGFloat = 44
    var ring: Bool = false
    var seen: Bool = true

    private var initial: String {
        let parts = name.split(separator: " ").filter { !$0.isEmpty }
        let last = parts.last.map { String($0.prefix(1)) } ?? ""
        let first = parts.first.map { String($0.prefix(1)) } ?? "?"
        // "T. St. John" reads better as "TJ"; single names stay as one letter.
        return parts.count > 1 ? (first + last).uppercased() : first.uppercased()
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .saturation(seen ? 1 : 0)
                    .opacity(seen ? 1 : 0.7)
            } else {
                Circle().fill(Theme.panelRaised)
                Text(initial).font(.brand(size * 0.36, .medium)).foregroundStyle(Theme.textDim)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if !seen {
                Circle().strokeBorder(Theme.textFaint, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            } else if ring {
                Circle().strokeBorder(Theme.gold, lineWidth: size > 40 ? 2 : 1.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(seen ? name : "\(name), not seen yet")
    }
}

extension TeamStore.Member {
    /// This phone's own photo for "me"; teammates show their initial until photos sync.
    @MainActor var photo: UIImage? { is_me == true ? ProfilePhoto.shared.image : nil }
}
