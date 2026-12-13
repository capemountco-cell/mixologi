import Foundation

/// Who is using the app on this phone. A mixologist sees tonight, the house book, practice and
/// themselves; a lead also sees the team, who has caught up on a change, and can change specs.
enum AppMode: String, CaseIterable, Identifiable {
    case mixologist, lead

    var id: String { rawValue }
    var title: String { self == .lead ? "Lead" : "Mixologist" }

    static let key = "app.mode"
    /// Set once the person has picked a mode, so the chooser shows only on first run.
    static let chosenKey = "app.mode.chosen"

    static var current: AppMode {
        AppMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .mixologist
    }
}

/// The app's main tabs. Team only appears in lead mode.
enum AppTab: String, CaseIterable, Identifiable {
    case tonight, team, book, practice, me

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tonight: return "Tonight"
        case .team: return "Team"
        case .book: return "House Book"
        case .practice: return "Practice"
        case .me: return "Me"
        }
    }

    static func tabs(for mode: AppMode) -> [AppTab] {
        mode == .lead ? [.tonight, .team, .book, .practice, .me] : [.tonight, .book, .practice, .me]
    }
}
