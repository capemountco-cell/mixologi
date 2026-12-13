import WidgetKit
import SwiftUI
import UIKit

// MARK: - Look

private enum W {
    static let bg = Color(red: 0.012, green: 0.012, blue: 0.012)
    static let bgTop = Color(red: 0.05, green: 0.05, blue: 0.067)
    static let panel = Color(red: 0.086, green: 0.075, blue: 0.055)
    static let gold = Color(red: 0.831, green: 0.737, blue: 0.525)
    static let amber = Color(red: 0.722, green: 0.592, blue: 0.353)
    static let text = Color(red: 0.957, green: 0.945, blue: 0.918)
    static let dim = Color(red: 0.639, green: 0.62, blue: 0.584)
    static let faint = Color(red: 0.557, green: 0.537, blue: 0.498)

    static func brand(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .ultraLight, .thin, .light: name = "Montserrat-Light"
        case .medium: name = "Montserrat-Medium"
        case .semibold, .bold, .heavy, .black: name = "Montserrat-SemiBold"
        default: name = "Montserrat-Regular"
        }
        return .custom(name, size: size)
    }

    static func caps(_ size: CGFloat) -> Font { brand(size, .medium) }

    static var background: some View {
        LinearGradient(colors: [bgTop, bg], startPoint: .top, endPoint: .bottom)
    }
}

private struct Face: View {
    var name: String
    var file: String?
    var size: CGFloat
    var seen = true

    var body: some View {
        ZStack {
            if let d = SharedStore.read(file), let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFill().saturation(seen ? 1 : 0).opacity(seen ? 1 : 0.7)
            } else {
                Circle().fill(W.panel)
                Text(initials).font(W.brand(size * 0.36, .medium)).foregroundStyle(W.dim)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if seen { Circle().strokeBorder(W.gold.opacity(0.9), lineWidth: 1.2) }
            else { Circle().strokeBorder(W.faint, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5])) }
        }
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        let first = parts.first.map { String($0.prefix(1)) } ?? "?"
        let last = parts.count > 1 ? parts.last.map { String($0.prefix(1)) } ?? "" : ""
        return (first + last).uppercased()
    }
}

private struct DrinkPic: View {
    var file: String?
    var size: CGFloat
    var body: some View {
        Group {
            if let d = SharedStore.read(file), let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                W.panel
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

private struct Ring: View {
    var value: Double
    var line: CGFloat = 6
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(W.gold, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct Pill: View {
    var title: String
    var filled = true
    var body: some View {
        Text(title).font(W.caps(10)).tracking(1.6).textCase(.uppercase)
            .foregroundStyle(filled ? Color.black : W.gold)
            .padding(.horizontal, 12).frame(height: 26)
            .background(Capsule().fill(filled ? W.gold : Color.clear))
            .overlay(Capsule().stroke(filled ? Color.clear : W.gold.opacity(0.55)))
    }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    var date: Date
    var snap: WidgetSnapshot
    var isPlaceholder = false
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: Date(), snap: .placeholder, isPlaceholder: true) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        if let s = SharedStore.load() { completion(SnapshotEntry(date: Date(), snap: s)) }
        else { completion(placeholder(in: context)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SharedStore.load().map { SnapshotEntry(date: Date(), snap: $0) } ?? placeholder(in: context)
        // The app reloads widgets whenever its state changes; this is only a safety net.
        completion(Timeline(entries: [entry], policy: .after(Date(timeIntervalSinceNow: 30 * 60))))
    }
}

private extension WidgetSnapshot {
    var studyValue: Double { total == 0 ? 0 : Double(memorised) / Double(total) }
    func firstName(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }
}

// MARK: - Tonight

struct TonightWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry
    private var s: WidgetSnapshot { entry.snap }

    var body: some View {
        content
            .containerBackground(for: .widget) { W.background }
            .widgetURL(s.change.map { WidgetLink.change($0.id) } ?? WidgetLink.tonight)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            if let c = s.change, !c.mine { Text("\(s.firstName(c.author)) changed \(c.drink)") }
            else if let c = s.change { Text("\(c.drink) · seen \(c.seen)/\(c.total)") }
            else { Text("\(s.memorised)/\(s.total) memorised") }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let c = s.change {
                    Text(c.mine ? "Seen \(c.seen) of \(c.total)" : c.author).font(.headline).widgetAccentable()
                    Text(c.mine ? "Your \(c.drink) change" : "Changed \(c.drink)").font(.caption)
                    Text(c.summary).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                } else {
                    Text("All caught up").font(.headline).widgetAccentable()
                    Text("\(s.memorised) of \(s.total) memorised").font(.caption)
                    if s.due > 0 { Text("\(s.due) to review").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            medium
        default:
            small
        }
    }

    @ViewBuilder private var small: some View {
        if let c = s.change, !c.mine {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Face(name: c.author, file: c.authorFace, size: 34)
                    Spacer()
                    Text("New").font(W.caps(9)).tracking(1.4).textCase(.uppercase).foregroundStyle(W.gold)
                }
                Spacer(minLength: 0)
                Text("\(s.firstName(c.author)) changed").font(.system(size: 12)).foregroundStyle(W.dim)
                Text(c.drink).font(W.brand(16, .medium)).foregroundStyle(W.text).lineLimit(2).minimumScaleFactor(0.8)
                Text(c.summary).font(.system(size: 11)).foregroundStyle(W.dim).lineLimit(2)
            }
        } else if let c = s.change {
            leadSmall(c)
        } else {
            caughtUp
        }
    }

    private func leadSmall(_ c: WidgetSnapshot.Change) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: -7) {
                ForEach(s.team.prefix(4)) { p in Face(name: p.name, file: p.face, size: 24, seen: p.seen) }
            }
            Spacer(minLength: 0)
            Text("\(c.seen) of \(c.total)").font(W.brand(24, .light)).foregroundStyle(W.text)
            Text("seen your \(c.drink) change").font(.system(size: 12)).foregroundStyle(W.dim).lineLimit(2)
        }
    }

    private var caughtUp: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tonight").font(W.caps(9)).tracking(1.6).textCase(.uppercase).foregroundStyle(W.gold)
            Spacer(minLength: 0)
            Text("All caught up").font(W.brand(16, .medium)).foregroundStyle(W.text)
            Text(s.due > 0 ? "\(s.due) \(s.due == 1 ? "drink" : "drinks") to review" : "\(s.memorised) of \(s.total) memorised")
                .font(.system(size: 12)).foregroundStyle(W.dim)
        }
    }

    @ViewBuilder private var medium: some View {
        if let c = s.change, !c.mine {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Face(name: c.author, file: c.authorFace, size: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(c.author).font(.system(size: 13, weight: .semibold)).foregroundStyle(W.text)
                            Text("changed \(c.drink)").font(.system(size: 12)).foregroundStyle(W.dim).lineLimit(1)
                        }
                    }
                    Text(c.summary).font(.system(size: 12)).foregroundStyle(W.text).lineLimit(2)
                    if !c.note.isEmpty {
                        Text("\u{201C}\(c.note)\u{201D}").font(.system(size: 11)).foregroundStyle(W.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Link(destination: WidgetLink.change(c.id)) { Pill(title: "Learn it") }
                }
                Spacer(minLength: 0)
                DrinkPic(file: c.drinkPhoto, size: 92)
            }
        } else if let c = s.change {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your \(c.drink) change").font(.system(size: 13, weight: .semibold)).foregroundStyle(W.text).lineLimit(1)
                    HStack(spacing: -7) {
                        ForEach(s.team.prefix(6)) { p in Face(name: p.name, file: p.face, size: 26, seen: p.seen) }
                    }
                    (Text("\(c.seen) of \(c.total)").fontWeight(.semibold) + Text(" seen it"))
                        .font(.system(size: 13)).foregroundStyle(W.text)
                    Spacer(minLength: 0)
                    if c.seen < c.total {
                        Link(destination: WidgetLink.remind) { Pill(title: "Remind", filled: false) }
                    }
                }
                Spacer(minLength: 0)
                DrinkPic(file: c.drinkPhoto, size: 92)
            }
        } else {
            HStack(spacing: 16) {
                ZStack {
                    Ring(value: s.studyValue, line: 7)
                    Text("\(s.memorised)").font(W.brand(22, .light)).foregroundStyle(W.text)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text("All caught up").font(W.brand(16, .medium)).foregroundStyle(W.text)
                    Text("\(s.memorised) of \(s.total) house drinks memorised").font(.system(size: 12)).foregroundStyle(W.dim)
                    if let n = s.nextDrink {
                        Text("Practise next: \(n)").font(.system(size: 12)).foregroundStyle(W.gold).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct TonightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Tonight", provider: SnapshotProvider()) { e in TonightWidgetView(entry: e) }
            .configurationDisplayName("Tonight")
            .description("The latest spec change, with who made it. Leads see who has seen theirs.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - House Book study

struct StudyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry
    private var s: WidgetSnapshot { entry.snap }

    var body: some View {
        content
            .containerBackground(for: .widget) { W.background }
            .widgetURL(WidgetLink.study)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: s.studyValue) {
                Image(systemName: "book.closed")
            } currentValueLabel: {
                Text("\(s.memorised)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("House Book").font(.headline).widgetAccentable()
                Text("\(s.memorised) of \(s.total) memorised").font(.caption)
                if let n = s.nextDrink { Text("Next: \(n)").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    ZStack {
                        Ring(value: s.studyValue, line: 6)
                        Text("\(Int((s.studyValue * 100).rounded()))%").font(W.brand(13, .medium)).foregroundStyle(W.text)
                    }
                    .frame(width: 56, height: 56)
                    Spacer()
                    if s.due > 0 {
                        Text("\(s.due) due").font(W.caps(9)).tracking(1.2).textCase(.uppercase).foregroundStyle(W.gold)
                    }
                }
                Spacer(minLength: 0)
                Text("\(s.memorised) of \(s.total) memorised").font(.system(size: 12)).foregroundStyle(W.dim)
                if let n = s.nextDrink {
                    Text(n).font(W.brand(15, .medium)).foregroundStyle(W.text).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }
}

struct StudyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Study", provider: SnapshotProvider()) { e in StudyWidgetView(entry: e) }
            .configurationDisplayName("House Book")
            .description("How much of the house book you know, and what to practise next.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Practise next

struct PractiseWidgetView: View {
    var entry: SnapshotEntry
    private var s: WidgetSnapshot { entry.snap }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let d = SharedStore.read(s.nextDrinkPhoto), let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFill()
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Practise").font(W.caps(9)).tracking(1.6).textCase(.uppercase).foregroundStyle(W.gold)
                Text(s.nextDrink ?? "Shake School").font(W.brand(15, .medium)).foregroundStyle(W.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(14)
        }
        .containerBackground(for: .widget) { W.background }
        .widgetURL(WidgetLink.practice)
    }
}

struct PractiseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Practise", provider: SnapshotProvider()) { e in PractiseWidgetView(entry: e) }
            .configurationDisplayName("Practise next")
            .description("The drink to build next with Hope.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}

// MARK: - Team (leads)

struct TeamWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry
    private var s: WidgetSnapshot { entry.snap }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.teamName ?? "Your team").font(W.caps(10)).tracking(1.6).textCase(.uppercase).foregroundStyle(W.gold)
                Spacer()
                Text("Team study").font(.system(size: 11)).foregroundStyle(W.faint)
            }
            if s.team.isEmpty {
                Spacer(minLength: 0)
                Text("Invite your team from the Team tab.").font(.system(size: 13)).foregroundStyle(W.dim)
                Spacer(minLength: 0)
            } else {
                ForEach(s.team.prefix(family == .systemLarge ? 7 : 3)) { p in
                    HStack(spacing: 10) {
                        Face(name: p.name, file: p.face, size: 24, seen: p.seen)
                        Text(s.firstName(p.name)).font(.system(size: 13)).foregroundStyle(W.text).frame(width: 64, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(progress(p) >= 0.5 ? W.gold : W.amber).frame(width: g.size.width * progress(p))
                            }
                        }
                        .frame(height: 4)
                        Text(p.total.map { "\(p.memorised ?? 0)/\($0)" } ?? "—").font(.system(size: 11)).foregroundStyle(W.dim)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Link(destination: WidgetLink.changeSpec) { Pill(title: "Change a spec") }
                if let c = s.change, c.mine, c.seen < c.total {
                    Link(destination: WidgetLink.remind) { Pill(title: "Remind", filled: false) }
                }
            }
        }
        .containerBackground(for: .widget) { W.background }
        .widgetURL(WidgetLink.team)
    }

    private func progress(_ p: WidgetSnapshot.Person) -> Double {
        guard let t = p.total, t > 0 else { return 0 }
        return min(1, Double(p.memorised ?? 0) / Double(t))
    }
}

struct TeamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Team", provider: SnapshotProvider()) { e in TeamWidgetView(entry: e) }
            .configurationDisplayName("Team (lead)")
            .description("Who has studied the house book, with quick Change a spec and Remind.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct MixologyWidgets: WidgetBundle {
    var body: some Widget {
        TonightWidget()
        StudyWidget()
        PractiseWidget()
        TeamWidget()
    }
}
