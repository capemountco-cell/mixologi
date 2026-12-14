import SwiftUI

/// Lets any screen jump to another tab (e.g. "See all" on Tonight opens Team).
private struct OpenTabKey: EnvironmentKey { static let defaultValue: (AppTab) -> Void = { _ in } }
extension EnvironmentValues {
    var openTab: (AppTab) -> Void {
        get { self[OpenTabKey.self] }
        set { self[OpenTabKey.self] = newValue }
    }
}

/// Tonight: the shift's agenda. Today's date, who's on and who has caught up (lead), what to study
/// (mixologist) and what changed. Only real team data; tasks and 86'd items come once the team
/// backend serves them.
struct TonightView: View {
    @AppStorage(AppMode.key) private var modeRaw = AppMode.mixologist.rawValue
    @AppStorage(SettingsKey.name) private var name = ""
    @State private var team = TeamStore.shared
    @State private var memory = MemoryStore.shared
    @State private var photo = ProfilePhoto.shared
    @Environment(\.openTab) private var openTab

    @State private var opening: TeamChange?
    @State private var picked: HouseDrink?
    @State private var study: StudyRequest?
    @State private var talking: HopeTalkRequest?
    @State private var editing: HouseDrink?
    @State private var pickingDrink = false
    @State private var reminding = false
    @State private var reminded = false

    private var mode: AppMode { AppMode(rawValue: modeRaw) ?? .mixologist }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if mode == .lead { leadContent } else { mixologistContent }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(LuxeBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { if team.team != nil { await team.refresh(alerting: false) } }
            .navigationDestination(item: $opening) { c in ChangeDetailView(change: c) }
            .navigationDestination(item: $picked) { d in
                HouseDrinkDetail(drink: d) { study = StudyRequest(drinks: [team.drink(d.id) ?? d], mode: .full) }
            }
            .sheet(isPresented: $pickingDrink) {
                DrinkPicker { d in
                    pickingDrink = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editing = d }
                }
            }
            .sheet(item: $editing) { d in SpecEditorView(drink: d) }
            .fullScreenCover(item: $study) { r in StudyView(drinks: r.drinks, mode: r.mode) }
            .fullScreenCover(item: $talking) { r in TalkToHopeView(request: r) }
            .onChange(of: team.opening?.id, initial: true) { _, id in
                // A tapped notification or banner: show that change here, with the tab bar.
                guard id != nil, let c = team.opening else { return }
                team.opening = nil
                opening = c
            }
            .onChange(of: team.wantsChangeSpec, initial: true) { _, want in
                guard want else { return }
                team.wantsChangeSpec = false
                pickingDrink = true
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 26) {
            ScreenHeader(title: "Tonight") {
                RoundIconButton(symbol: "waveform", label: "Talk to Hope") { talking = .quiz }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.display(32)).foregroundStyle(Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    Text(mode == .lead ? "Lead" : "Mixologist").font(.caps(10)).tracking(1.8).textCase(.uppercase)
                        .foregroundStyle(Color(hex: 0x0A0906))
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(Theme.gold))
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Mixologist

    @ViewBuilder private var mixologistContent: some View {
        beforeShiftCard
        if team.team != nil { changedSection }
        if team.team == nil {
            Button { openTab(.me) } label: {
                Text("On a team? Join it in Me to get spec changes the moment your lead makes them.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
    }

    /// Study before service: unread changes and specs due, with one button into a session.
    private var beforeShiftCard: some View {
        let due = memory.due
        let drinks = team.drinks
        let unread = team.team == nil ? 0 : team.unseen.filter { $0.mine != true }.count
        let line: String = {
            let specs = "\(due.count) \(due.count == 1 ? "spec" : "specs") due"
            if unread > 0 { return "\(unread) changed \(unread == 1 ? "drink" : "drinks") to read, \(specs)" }
            return due.isEmpty ? "Nothing due tonight" : specs
        }()
        return VStack(alignment: .leading, spacing: 0) {
            SectionCaps(title: "Before your shift")
            Text(line).font(.system(size: 17)).foregroundStyle(Theme.text).padding(.top, 8)
            Text("About \(max(2, (due.count + unread) * 2)) minutes with Hope · \(memory.memorised) of \(drinks.count) memorised")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim).padding(.top, 4)
            StudyBar(value: Double(memory.memorised) / Double(max(1, drinks.count)))
                .padding(.top, 12)
            Button {
                let changed = team.unseen.filter { $0.mine != true }.compactMap { team.drink($0.drink_id) }
                let dueDrinks = due.compactMap(team.drink)
                var list = changed + dueDrinks.filter { d in !changed.contains { $0.id == d.id } }
                if list.isEmpty { list = Array(drinks.shuffled().prefix(5)) }
                study = StudyRequest(drinks: list, mode: .full)
            } label: {
                Text(unread > 0 ? "Study the changes" : (due.isEmpty ? "Quiz me anyway" : "Start studying"))
                    .font(.caps(12)).tracking(2).textCase(.uppercase).foregroundStyle(Color(hex: 0x0A0906))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(Theme.gold))
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
        }
        .padding(16)
        .agendaCard()
    }

    // MARK: Lead

    @ViewBuilder private var leadContent: some View {
        if team.team == nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("Start your team").font(.system(size: 17)).foregroundStyle(Theme.text)
                Text("Create a team and share its code. Every spec you change reaches your team with your photo and name, and you'll see who has caught up.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                GoldActionButton(title: "Set up the team", symbol: "person.2") { openTab(.team) }
            }
            .padding(16)
            .agendaCard()
        } else {
            onTonightCard
            GoldActionButton(title: "Change a spec", symbol: "pencil") { pickingDrink = true }
            changedSection
        }
    }

    /// The team, ringed in gold once they've read the latest change, and a button to nudge the rest.
    private var onTonightCard: some View {
        let crew: [CrewMember] = team.members.filter { $0.is_me != true }.prefix(10).map {
            CrewMember(name: $0.firstName, image: $0.photo, caughtUp: $0.seen_latest == true)
        }
        let caught = crew.filter(\.caughtUp).count
        let behind = crew.filter { !$0.caughtUp }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                SectionCaps(title: "Your team")
                Spacer()
                if !crew.isEmpty {
                    Text("\(caught) of \(crew.count) caught up").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
            }
            if crew.isEmpty {
                Text("No one else has joined yet. Share your code from the Team tab.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 14) {
                    ForEach(Array(crew.enumerated()), id: \.offset) { _, p in
                        VStack(spacing: 6) {
                            Avatar(name: p.name, image: p.image, size: 44)
                                .padding(2)
                                .overlay(Circle().stroke(p.caughtUp ? Theme.gold : Color.white.opacity(0.12), lineWidth: 2))
                            Text(p.name).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(p.caughtUp ? "Caught up" : (reminded ? "Reminded" : "Not read"))
                                .font(.system(size: 11)).foregroundStyle(p.caughtUp ? Theme.textDim : Theme.pink)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !behind.isEmpty {
                Button {
                    reminding = true
                    Task {
                        let ok = await team.remind()
                        reminding = false
                        reminded = ok
                    }
                } label: {
                    HStack(spacing: 8) {
                        if reminding { ProgressView().controlSize(.small).tint(Theme.gold) }
                        Text(reminded ? "Reminded " + Self.names(behind.map(\.name))
                                      : "Remind the \(behind.count) who haven\u{2019}t read")
                            .font(.caps(11)).tracking(1.8).textCase(.uppercase)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Theme.gold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(Capsule().stroke(Theme.gold.opacity(0.35)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(reminding || reminded)
                .accessibilityHint("Sends them a notification from you")
            }
        }
        .padding(16)
        .agendaCard()
    }

    // MARK: Shared sections

    /// Recent spec changes: the lead sees who has read each, a mixologist marks them read.
    private var changedSection: some View {
        let others = max(team.members.count - 1, 0)
        let items: [AgendaChange] = team.changes.prefix(3).map { c in
                AgendaChange(id: c.id, drink: team.drink(c.drink_id) ?? HouseBook.drink(c.drink_id), name: c.drink_name,
                             what: c.changes.prefix(2).map(\.short).joined(separator: ". "),
                             by: (c.mine == true ? "You" : c.author_name) + " · " + c.date.formatted(.relative(presentation: .named)),
                             byName: c.author_name, byImage: c.authorImage,
                             read: c.mine == true ? "Read by \(min(others, c.seen_count ?? 0)) of \(others)" : nil,
                             seen: c.seen_by_me == true || c.mine == true, change: c)
            }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionCaps(title: "Changed for tonight")
                Spacer()
                Text("latest").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
            }
            .padding(.top, 8)
            if items.isEmpty {
                Text("No spec changes yet.").font(.system(size: 14)).foregroundStyle(Theme.textDim)
            }
            ForEach(items) { c in changeRow(c) }
        }
    }

    private func changeRow(_ c: AgendaChange) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                if let d = c.drink { DrinkThumb(drink: d, size: 60) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.name).font(.system(size: 16)).foregroundStyle(Theme.text)
                    Text(c.what).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Avatar(name: c.byName, image: c.byImage, size: 22)
                Text(c.by).font(.system(size: 13)).foregroundStyle(Theme.textFaint).lineLimit(1)
                Spacer(minLength: 6)
                if let read = c.read {
                    Text(read).font(.system(size: 13)).foregroundStyle(Theme.gold)
                } else {
                    let seen = c.seen
                    Button {
                        if let ch = c.change { team.markSeen([ch.id]) }
                    } label: {
                        Text(seen ? "Read" : "Mark as read").font(.system(size: 13))
                            .foregroundStyle(seen ? Theme.textFaint : Theme.gold)
                            .padding(.horizontal, 12).frame(minHeight: 32)
                            .overlay(Capsule().stroke(seen ? Color.white.opacity(0.12) : Theme.gold.opacity(0.4)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(seen)
                    .frame(minHeight: 44)
                }
            }
            .padding(.top, 10)
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
        }
        .padding(14)
        .agendaCard()
        .contentShape(Rectangle())
        .onTapGesture { if let ch = c.change { opening = ch } else if let d = c.drink { picked = d } }
        .accessibilityAction(named: "Open") { if let ch = c.change { opening = ch } else if let d = c.drink { picked = d } }
    }

    /// "1.5 oz Vanilla Syrup" shows as "1.5 oz" when the row already names the ingredient.
    static func amount(_ s: String, label: String) -> String {
        guard s.count > label.count, s.hasSuffix(label) else { return s }
        return String(s.dropLast(label.count)).trimmingCharacters(in: .whitespaces)
    }

    static func names(_ list: [String]) -> String {
        let first = list.map { $0.split(separator: " ").first.map(String.init) ?? $0 }
        switch first.count {
        case 0: return ""
        case 1: return first[0]
        case 2: return "\(first[0]) & \(first[1])"
        default: return "\(first.count) people"
        }
    }
}

/// A thin gold bar for how much of the house book someone has memorised.
struct StudyBar: View {
    var value: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.chip)
                Capsule().fill(value >= 0.5 ? Theme.gold : Theme.amber).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("\(Int((value * 100).rounded())) percent memorised")
    }
}

// MARK: - Agenda pieces

private struct SectionCaps: View {
    var title: String
    var body: some View {
        Text(title).font(.caps(11)).tracking(2.6).textCase(.uppercase).foregroundStyle(Theme.gold)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    func agendaCard() -> some View {
        background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.stroke))
    }
}

struct CrewMember {
    var name: String
    var image: UIImage?
    var caughtUp: Bool
}

struct AgendaChange: Identifiable {
    var id: String
    var drink: HouseDrink?
    var name: String
    var what: String
    var by: String
    var byName: String
    var byImage: UIImage?
    /// The lead's read count; nil shows a Mark as read button instead.
    var read: String?
    var seen: Bool
    var change: TeamChange?
}
