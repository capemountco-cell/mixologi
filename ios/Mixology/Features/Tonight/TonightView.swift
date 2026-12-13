import SwiftUI

/// Lets any screen jump to another tab (e.g. "See all" on Tonight opens Team).
private struct OpenTabKey: EnvironmentKey { static let defaultValue: (AppTab) -> Void = { _ in } }
extension EnvironmentValues {
    var openTab: (AppTab) -> Void {
        get { self[OpenTabKey.self] }
        set { self[OpenTabKey.self] = newValue }
    }
}

/// Tonight: the one screen to open before service. A mixologist sees what changed, what to
/// review and what to practise; a lead sees their latest change, who has caught up, and the team.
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

    private var mode: AppMode { AppMode(rawValue: modeRaw) ?? .mixologist }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Tonight").capsLabel(Theme.gold)
                    if mode == .lead {
                        Text("Lead").font(.caps(9)).tracking(1.4).textCase(.uppercase)
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 8).frame(height: 18)
                            .background(Capsule().fill(Theme.gold))
                    }
                }
                Text(mode == .lead ? (team.team?.name ?? "Your bar") : "Ready for service")
                    .font(.display(30)).foregroundStyle(Theme.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            IconButton(symbol: "waveform", label: "Talk to Hope") { talking = .quiz }
        }
    }

    // MARK: Mixologist

    @ViewBuilder private var mixologistContent: some View {
        if let c = team.unseen.first(where: { $0.mine != true }) {
            changeCard(c)
        }
        studyCard
        if let d = nextDrink {
            Button { picked = d } label: {
                HStack(spacing: 14) {
                    DrinkThumb(drink: d, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Practise \(d.name)").font(.system(size: 16)).foregroundStyle(Theme.text)
                        Text("Build it on camera with Hope").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                }
                .padding(14)
                .glass(22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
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

    /// A spec change from the team this phone hasn't opened yet: who made it, and exactly what moved.
    private func changeCard(_ c: TeamChange) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Avatar(name: c.author_name, image: c.authorImage, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    (Text(c.author_name).fontWeight(.semibold) + Text(" changed \(c.drink_name)"))
                        .font(.system(size: 16)).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(c.changes.count) \(c.changes.count == 1 ? "change" : "changes") · \(c.date.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
            }
            VStack(spacing: 8) {
                ForEach(Array(c.changes.prefix(4).enumerated()), id: \.offset) { _, ch in diffRow(ch) }
                if c.changes.count > 4 {
                    Text("+ \(c.changes.count - 4) more").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !c.note.isEmpty {
                Text("\u{201C}\(c.note)\u{201D}").font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { team.markSeen([c.id]) } label: {
                    Text("Got it").font(.caps(12)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(Capsule().stroke(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
                Button {
                    team.markSeen([c.id])
                    if let d = team.drink(c.drink_id) { study = StudyRequest(drinks: [d], mode: .full) }
                } label: {
                    Text("Learn it").font(.caps(12)).tracking(2).textCase(.uppercase).foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Capsule().fill(Theme.gold))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.panelRaised))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.gold.opacity(0.35)))
        .contentShape(Rectangle())
        .onTapGesture { opening = c }
        .accessibilityAction(named: "Open change") { opening = c }
    }

    private func diffRow(_ ch: SpecChange) -> some View {
        HStack(spacing: 8) {
            Text(ch.kind == .changed ? ch.label : ch.short).font(.system(size: 15)).foregroundStyle(Theme.text)
                .lineLimit(2)
            Spacer(minLength: 6)
            if ch.kind == .changed {
                Text(Self.amount(ch.old, label: ch.label)).font(.system(size: 14)).strikethrough().foregroundStyle(Theme.textFaint)
                Text(Self.amount(ch.new, label: ch.label)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.gold)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(ch.kind == .changed ? "\(ch.label): was \(ch.old), now \(ch.new)" : ch.short)
    }

    /// "1.5 oz Vanilla Syrup" shows as "1.5 oz" when the row already names the ingredient.
    static func amount(_ s: String, label: String) -> String {
        guard s.count > label.count, s.hasSuffix(label) else { return s }
        return String(s.dropLast(label.count)).trimmingCharacters(in: .whitespaces)
    }

    private var studyCard: some View {
        let due = memory.due
        let drinks = team.drinks
        return Button {
            let ids = due.isEmpty ? Array(drinks.shuffled().prefix(5)).map(\.id) : due
            study = StudyRequest(drinks: ids.compactMap(team.drink), mode: .full)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    HStack(spacing: -10) {
                        ForEach(due.prefix(3).compactMap(team.drink)) { d in
                            DrinkThumb(drink: d, size: 40).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.panel, lineWidth: 2))
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(due.isEmpty ? "Nothing due tonight" : "\(due.count) \(due.count == 1 ? "drink" : "drinks") to review")
                            .font(.system(size: 16)).foregroundStyle(Theme.text)
                        Text("About \(max(1, due.count * 2)) minutes · \(memory.memorised) of \(drinks.count) memorised")
                            .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    }
                    Spacer(minLength: 0)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.chip)
                        Capsule().fill(Theme.gold).frame(width: g.size.width * Double(memory.memorised) / Double(max(1, drinks.count)))
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
                Text(due.isEmpty ? "Quiz me anyway" : "Start studying")
                    .font(.caps(12)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .overlay(Capsule().stroke(Theme.gold.opacity(0.4)))
            }
            .padding(18)
            .glass(22)
        }
        .buttonStyle(.plain)
    }

    /// What to practise next: the first drink that's due, else the weakest one.
    private var nextDrink: HouseDrink? {
        if let id = memory.due.first, let d = team.drink(id) { return d }
        return team.drinks.min { memory.deck.strength($0.id) < memory.deck.strength($1.id) }
    }

    // MARK: Lead

    @ViewBuilder private var leadContent: some View {
        if team.team == nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("Start your team").font(.system(size: 17)).foregroundStyle(Theme.text)
                Text("Create a team and share its code. Every spec you change reaches your team with your photo and name, and you'll see who has caught up.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Set up the team", symbol: "person.2") { openTab(.team) }
            }
            .padding(18)
            .glass(22)
        } else {
            if let c = team.changes.first(where: { $0.mine == true }) { myChangeCard(c) }
            Button { pickingDrink = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pencil").font(.system(size: 15, weight: .medium))
                    Text("Change a spec").font(.caps(13)).tracking(2.6).textCase(.uppercase)
                }
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(Theme.gold))
            }
            .buttonStyle(.plain)
            if let c = team.unseen.first(where: { $0.mine != true }) { changeCard(c) }
            teamList
        }
    }

    /// The lead's latest change, with a face for everyone and who has seen it.
    private func myChangeCard(_ c: TeamChange) -> some View {
        let latest = team.changes.first?.id == c.id
        let others = team.members.filter { $0.is_me != true }
        let seenCount = latest ? others.filter { $0.seen_latest == true }.count : min(others.count, c.seen_count ?? 0)
        let notSeen = latest ? others.filter { $0.seen_latest != true } : []
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let d = HouseBook.drink(c.drink_id) { DrinkThumb(drink: d, size: 44) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("You changed \(c.drink_name)").font(.system(size: 16)).foregroundStyle(Theme.text)
                    Text("\(c.changes.count) \(c.changes.count == 1 ? "change" : "changes") · \(c.date.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
            }
            if !others.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: -8) {
                        ForEach(Array(others.prefix(6).enumerated()), id: \.offset) { _, m in
                            Avatar(name: m.name, image: m.photo, size: 32, ring: true, seen: !latest || m.seen_latest == true)
                                .background(Circle().fill(Theme.panelRaised))
                        }
                    }
                    (Text("\(seenCount) of \(others.count)").fontWeight(.semibold) + Text(" seen it"))
                        .font(.system(size: 15)).foregroundStyle(Theme.text)
                }
                .accessibilityElement(children: .combine)
            }
            if !notSeen.isEmpty {
                Button {
                    reminding = true
                    Task {
                        await team.remind()
                        reminding = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if reminding { ProgressView().controlSize(.small).tint(Theme.gold) }
                        Text("Remind " + Self.names(notSeen.map(\.name)))
                            .font(.caps(12)).tracking(2).textCase(.uppercase)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Theme.gold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(Capsule().stroke(Theme.gold.opacity(0.5)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(reminding)
                .accessibilityHint("Sends them a notification from you")
            }
        }
        .padding(18)
        .glass(22)
        .contentShape(Rectangle())
        .onTapGesture { opening = c }
        .accessibilityAction(named: "Open change") { opening = c }
    }

    private var teamList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your team").capsLabel(Theme.textDim)
                Spacer()
                Button("See all") { openTab(.team) }.font(.system(size: 14)).foregroundStyle(Theme.gold)
                    .frame(minHeight: 44)
            }
            ForEach(Array(team.members.prefix(5).enumerated()), id: \.offset) { _, m in
                HStack(spacing: 12) {
                    Avatar(name: m.name, image: m.photo, size: 40, ring: m.is_me == true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.is_me == true ? "\(m.name) (you)" : m.name).font(.system(size: 16)).foregroundStyle(Theme.text)
                        if let p = m.progress, let n = m.memorised, let t = m.deck_total {
                            HStack(spacing: 8) {
                                StudyBar(value: p).frame(width: 72)
                                Text("\(n)/\(t) memorised").font(.system(size: 12)).foregroundStyle(Theme.textDim)
                            }
                        } else {
                            Text(m.role == "lead" ? "Lead" : "Mixologist").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                        }
                    }
                    Spacer()
                    if m.is_me != true {
                        Text(m.seen_latest == true ? "Seen" : "Not yet").font(.system(size: 13))
                            .foregroundStyle(m.seen_latest == true ? Theme.textDim : Theme.pink)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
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
