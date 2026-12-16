import SwiftUI
import Observation

/// Remembers how well each house drink is known. Stored as JSON in UserDefaults so it survives
/// reinstalls of the same build and needs no database migration.
@MainActor
@Observable
final class MemoryStore {
    static let shared = MemoryStore()
    private static let key = "houseBook.memoryDeck.v1"

    private(set) var deck: MemoryDeck

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let d = try? JSONDecoder().decode(MemoryDeck.self, from: data) {
            deck = d
        } else {
            deck = MemoryDeck()
        }
    }

    func record(_ id: String, correct: Bool) {
        deck.record(id, correct: correct)
        if let data = try? JSONEncoder().encode(deck) { UserDefaults.standard.set(data, forKey: Self.key) }
        WidgetWriter.setNeedsUpdate()
        Task { await TeamStore.shared.reportProgress() }
    }

    var ids: [String] { HouseBook.drinks.map(\.id) }  // ids never change with team edits
    var memorised: Int { deck.memorisedCount(ids) }
    var due: [String] { deck.due(ids, limit: 5) }
}

struct StudyRequest: Identifiable {
    let id = UUID()
    var drinks: [HouseDrink]
    var mode: StudyMode
}

struct HouseBookView: View {
    @State private var store = MemoryStore.shared
    @State private var team = TeamStore.shared
    @State private var picked: HouseDrink?
    @State private var study: StudyRequest?
    @State private var showTeam = false
    @State private var talking: HopeTalkRequest?
    @State private var editing: HouseDrink?
    @State private var edits = RecipeEdits.shared
    @State private var cheatSheet: SharedFile?
    @State private var cheatFailed = false

    /// The book as the team has it: printed specs with the latest team changes applied.
    private var drinks: [HouseDrink] { team.drinks }
    private var singles: [HouseDrink] { drinks.filter { $0.flight == nil } }
    private var flight: [HouseDrink] { drinks.filter { $0.flight != nil } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header.padding(.bottom, 4)
                    if let c = team.unseen.first { changedCard(c) }
                    progressCard
                    cheatSheetCard
                    SectionHeader(title: "Cocktails", trailing: "\(singles.count)")
                    VStack(spacing: 10) {
                        ForEach(singles) { d in row(d) }
                    }
                    SectionHeader(title: flight.first?.flight ?? "Flight", trailing: "\(flight.count)")
                    Text(HouseBook.kingsBlurb).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 10) {
                        ForEach(flight) { d in row(d) }
                    }
                    SectionHeader(title: "House syrups")
                    ForEach(HouseBook.houseSyrups) { c in ComponentCard(component: c) }
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(LuxeBackground())
            .safeAreaInset(edge: .bottom) {
                HopeDock(id: "book", line: "This is your house book. Tap Study now and I'll quiz you on whatever's due tonight. Tap any drink to hear its spec, or build it with me on camera.")
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $picked) { d in
                HouseDrinkDetail(drink: d) { study = StudyRequest(drinks: [team.drink(d.id) ?? d], mode: .full) }
            }
            .navigationDestination(isPresented: $showTeam) { TeamView(embedded: true) }
            .sheet(item: $editing) { d in SpecEditorView(drink: d) }
            .fullScreenCover(item: $talking) { r in TalkToHopeView(request: r) }
            .fullScreenCover(item: $study) { r in StudyView(drinks: r.drinks, mode: r.mode) }
            .sheet(item: $cheatSheet) { f in ShareSheet(items: [f.url]).ignoresSafeArea() }
            .alert("Couldn't make the cheat sheet", isPresented: $cheatFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
        }
    }

    /// One tap: every spec as the team has it, with a memory cue, laid out to print on one sheet.
    private var cheatSheetCard: some View {
        Button {
            do { cheatSheet = SharedFile(url: try CheatSheetPDF.make(drinks: drinks)) }
            catch { cheatFailed = true }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "printer")
                    .font(.system(size: 18, weight: .regular)).foregroundStyle(Theme.gold)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.gold.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cheat sheet").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                    Text("Every spec and its memory cue on one sheet. Print it or save it.")
                        .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.textDim)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textFaint)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panelRaised))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cheat sheet")
        .accessibilityHint("Makes a printable PDF of every spec with a memory cue")
    }

    private var header: some View {
        ScreenHeader(title: HouseBook.title, subtitle: HouseBook.subtitle) {
                RoundIconButton(symbol: "waveform", label: "Talk to Hope") { talking = .quiz }
            } trailing: {
                RoundIconButton(symbol: "person.2", label: team.unseen.isEmpty ? "Your team" : "Your team, \(team.unseen.count) new changes") { showTeam = true }
                    .overlay(alignment: .topTrailing) {
                        if !team.unseen.isEmpty {
                            Text("\(team.unseen.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                                .frame(minWidth: 16, minHeight: 16).background(Circle().fill(Theme.gold))
                                .offset(x: 3, y: -3)
                                .accessibilityHidden(true)
                        }
                    }
        }
    }

    /// A team change this bartender hasn't opened yet.
    private func changedCard(_ c: TeamChange) -> some View {
        Button { showTeam = true } label: {
            HStack(alignment: .top, spacing: 12) {
                if let d = HouseBook.drink(c.drink_id) { DrinkThumb(drink: d, size: 52) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("What changed · \(c.author_name)").capsLabel(Theme.gold, size: 10)
                    Text("\(c.drink_name) changed").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                    Text(c.summary).font(.system(size: 13)).foregroundStyle(Theme.textDim).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textFaint)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panelRaised))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.gold.opacity(0.34)))
        }
        .buttonStyle(.plain)
    }

    private var progressCard: some View {
        let total = drinks.count
        let due = store.due
        return Card {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 18) {
                    ZStack {
                        ScoreRing(progress: Double(store.memorised) / Double(total), color: Theme.gold, lineWidth: 3)
                        VStack(spacing: 0) {
                            Text("\(store.memorised)").font(.display(30)).foregroundStyle(Theme.text)
                            Text("of \(total)").font(.system(size: 11, weight: .light)).foregroundStyle(Theme.textDim)
                        }
                    }
                    .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Memorised").capsLabel(Theme.textDim)
                        Text(due.isEmpty ? "Nothing due. Come back later, or quiz yourself."
                                         : "\(due.count) \(due.count == 1 ? "drink is" : "drinks are") ready to review.")
                            .font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                PrimaryButton(title: due.isEmpty ? "Study all" : "Study now", symbol: "brain.head.profile") {
                    let ids = due.isEmpty ? Array(drinks.shuffled().prefix(5)).map(\.id) : due
                    study = StudyRequest(drinks: ids.compactMap(team.drink), mode: .full)
                }
                Button {
                    study = StudyRequest(drinks: Array(drinks.shuffled().prefix(6)), mode: .quiz)
                } label: {
                    Text("Quick quiz").font(.caps(12)).tracking(2.6).textCase(.uppercase)
                        .foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ d: HouseDrink) -> some View {
        HStack(spacing: 0) {
            Button { picked = d } label: {
                HStack(spacing: 14) {
                    DrinkThumb(drink: d, size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(d.name).font(.system(size: 17, weight: .regular)).foregroundStyle(Theme.text)
                        Text(d.menu).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.textDim)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        if team.team == nil && edits.isEdited(d.id) {
                            Text("Edited").capsLabel(Theme.gold, size: 9)
                        }
                    }
                    Spacer(minLength: 6)
                    MasteryDots(strength: store.deck.strength(d.id), memorised: store.deck.isMemorised(d.id))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(store.deck.isMemorised(d.id) ? "Memorised" : "Not memorised yet")
            if team.canEdit {
                Button { editing = d } label: {
                    Image(systemName: "pencil").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.gold)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(d.name)")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.stroke, lineWidth: 0.5))
        .contextMenu {
            if team.canEdit { Button("Edit recipe", systemImage: "pencil") { editing = d } }
        }
    }
}

/// Photo from the book, or a quiet monogram when the book has none.
struct DrinkThumb: View {
    let drink: HouseDrink
    var size: CGFloat
    var body: some View {
        Group {
            if let p = drink.photo {
                Image(p).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Theme.panelRaised, Theme.panel], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "wineglass").font(.system(size: size * 0.34, weight: .ultraLight)).foregroundStyle(Theme.gold)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct MasteryDots: View {
    var strength: Double
    var memorised: Bool
    var body: some View {
        let filled = Int((strength * 5).rounded())
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { i in
                Circle().fill(i < filled ? Theme.gold : Theme.chip).frame(width: 5, height: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

struct ComponentCard: View {
    let component: HouseComponent
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(component.name).font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
            ForEach(component.lines, id: \.self) { l in
                Text(l).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panel))
    }
}

struct HouseDrinkDetail: View {
    /// The drink as it was when opened; the page shows its latest spec, so edits appear straight away.
    let initial: HouseDrink
    var onStudy: () -> Void
    @State private var team = TeamStore.shared
    @State private var edits = RecipeEdits.shared
    @State private var editing = false
    @Environment(\.isPresented) private var isPresented
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.voiceOn) private var voiceOn = true
    @State private var voice = CoachVoice()
    @State private var session: SessionViewModel?
    @State private var store = MemoryStore.shared
    @State private var talking: HopeTalkRequest?
    @State private var watching = false

    init(drink: HouseDrink, onStudy: @escaping () -> Void) {
        self.initial = drink
        self.onStudy = onStudy
    }

    private var drink: HouseDrink { team.drink(initial.id) ?? initial }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                VStack(alignment: .leading, spacing: 20) {
                    if !drink.blurb.isEmpty {
                        Text(drink.blurb).font(.system(size: 15, weight: .light)).italic().foregroundStyle(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 10) {
                        Button {
                            CoachVoice.configureAudioSession()
                            voice.say(drink.spokenSpec, priority: 3)
                        } label: { pill("Hear the spec", "speaker.wave.2") }
                        .buttonStyle(.plain)
                        Button {
                            voice.stop()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onStudy() }
                        } label: { pill("Test me", "brain.head.profile") }
                        .buttonStyle(.plain)
                    }
                    Button { voice.stop(); talking = .recite(drink) } label: { pill("Say it to Hope", "waveform") }
                        .buttonStyle(.plain)

                    SectionHeader(title: "Spec", trailing: drink.style)
                    VStack(spacing: 0) {
                        ForEach(Array(drink.ingredients.enumerated()), id: \.offset) { _, i in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(i.amount).font(.system(size: 16, weight: .light, design: .serif))
                                    .foregroundStyle(Theme.gold).frame(width: 74, alignment: .leading)
                                Text(i.item).font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                                Spacer(minLength: 4)
                                if i.batched { Text("batch").capsLabel(Theme.textFaint, size: 9) }
                                if i.stage != .tin { Text(i.stage == .top ? "top" : "glass").capsLabel(Theme.textFaint, size: 9) }
                            }
                            .padding(.vertical, 9)
                            Rectangle().fill(Theme.stroke).frame(height: 0.5)
                        }
                    }

                    HStack(spacing: 10) {
                        fact("Glass", drink.glass)
                        fact("Ice", drink.ice)
                    }
                    fact("Garnish", drink.garnish)
                    if !drink.bookNote.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.gold)
                            Text("Book note: " + drink.bookNote).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.textDim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    SectionHeader(title: "Build")
                    Button { voice.stop(); watching = true } label: { pill("Watch the build", "play.rectangle") }
                        .buttonStyle(.plain)
                    ForEach(Array(drink.steps.enumerated()), id: \.offset) { n, s in
                        HStack(alignment: .top, spacing: 12) {
                            NumberBadge(n: n + 1)
                            Text(s).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }

                    if !drink.batch.isEmpty {
                        SectionHeader(title: "Batch")
                        Text(drink.batch).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !drink.components.isEmpty {
                        SectionHeader(title: "Prep")
                        ForEach(drink.components) { c in ComponentCard(component: c) }
                    }

                    PrimaryButton(title: "Build it with Hope", symbol: "camera") {
                        voice.stop()
                        session = SessionViewModel(plan: .recipe(drink.recipe()), settings: .load(), personalBest: 0)
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .ignoresSafeArea(edges: .top)
        .background(LuxeBackground())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onDisappear { voice.stop() }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            HStack {
                if isPresented {
                    RoundIconButton(symbol: "chevron.left", label: "Back", onPhoto: true) { voice.stop(); dismiss() }
                }
                Spacer()
                if team.canEdit {
                    RoundIconButton(symbol: "pencil", label: "Edit \(drink.name)", onPhoto: true) { voice.stop(); editing = true }
                }
            }
            .padding(.horizontal, 16).padding(.top, 4)
        }
        .sheet(isPresented: $editing) { SpecEditorView(drink: drink) }
        .fullScreenCover(item: $session) { m in SessionView(model: m) }
        .fullScreenCover(item: $talking) { r in TalkToHopeView(request: r) }
        .fullScreenCover(isPresented: $watching) {
            DrinkTutorialView(drink: drink,
                              onRecite: { talking = .recite(drink) },
                              onBuild: { session = SessionViewModel(plan: .recipe(drink.recipe()), settings: .load(), personalBest: 0) })
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if let p = drink.photo {
                Image(p).resizable().scaledToFill()
                    .frame(height: 340).frame(maxWidth: .infinity).clipped()
            } else {
                Rectangle().fill(LinearGradient(colors: [Theme.panelRaised, .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 220)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.55), Theme.bg], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(drink.flight?.uppercased() ?? HouseBook.title.uppercased()).capsLabel(Theme.gold, size: 10)
                Text(drink.name).font(.display(38)).foregroundStyle(Theme.text)
                Text(drink.menu).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    MasteryDots(strength: store.deck.strength(drink.id), memorised: store.deck.isMemorised(drink.id))
                    Text(store.deck.isMemorised(drink.id) ? "Memorised" : "Learning").capsLabel(Theme.textFaint, size: 9)
                    if team.team == nil && edits.isEdited(drink.id) {
                        Text("· Edited on this phone").capsLabel(Theme.gold, size: 9)
                    }
                }
            }
            .padding(20)
        }
    }

    private func pill(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, weight: .light))
            Text(title).font(.caps(11)).tracking(2).textCase(.uppercase)
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Capsule().fill(Theme.panel))
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 0.5))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).capsLabel(Theme.textFaint, size: 10)
            Text(value).font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panel))
    }
}

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}
