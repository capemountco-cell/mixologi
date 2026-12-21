import SwiftUI
import SwiftData

struct RecipesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedRecipe.createdAt, order: .reverse) private var saved: [SavedRecipe]
    @Query private var sessions: [BarSession]
    @State private var picked: Recipe?
    @State private var asking = false
    @State private var page: Page = .recipes
    @State private var scan = BarScanModel()

    enum Page: String, CaseIterable { case recipes = "Recipes", scan = "Bar Scan" }

    /// Opened from Practice: straight onto Bar Scan, or with "Ask Hope" already up.
    init(startPage: Page = .recipes, ask: Bool = false) {
        _page = State(initialValue: startPage)
        _asking = State(initialValue: ask)
    }

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }

    var body: some View {
        Group {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageToggle(page: $page)
                    VStack(spacing: 6) {
                        ScreenHeader(title: page == .recipes ? "RECIPES" : "BAR SCAN")
                        Text(page == .recipes ? "Build a drink step by step while Hope measures every pour, shake and stir."
                             : "Snap your bar, or upload or scan your inventory. Hope reads it all and invents three drinks from what you have.")
                            .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                    }
                    .frame(maxWidth: .infinity)
                    if page == .scan {
                        BarScanView(model: scan) { r in picked = r }
                    } else {
                        recipeList
                    }
                }
                .padding(16)
            }
            .onChange(of: scan.writing) { _, writing in
                guard writing || !scan.options.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.4)) { proxy.scrollTo(BarScanView.optionsAnchor, anchor: .bottom) }
            }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(LuxeBackground())
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $picked) { r in RecipeDetailSheet(recipe: r, personalBest: stats.personalBest(r.id)) }
            .sheet(isPresented: $asking) { AskHopeSheet { r in picked = r } }
        }
    }

    @ViewBuilder private var recipeList: some View {
                    Button { asking = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").font(.brand(22, .regular)).foregroundStyle(.black)
                                .frame(width: 48, height: 48).background(Circle().fill(Theme.lime))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ask Hope for a recipe").font(.system(size: 17, weight: .regular)).foregroundStyle(Theme.text)
                                Text("Any classic or an idea: \"a smoky mezcal sour\"").font(.system(size: 14)).foregroundStyle(Theme.textDim)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.textFaint)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius + 4).stroke(Theme.lime.opacity(0.5)))
                    }
                    .buttonStyle(.plain)

                    let all = saved.compactMap { s in s.recipe.map { (s, $0) } }
                    let scanned = all.filter { $0.1.isBarScan }
                    let mine = all.filter { !$0.1.isBarScan }
                    if !scanned.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeader(title: "Bar Scan creations", trailing: "\(scanned.count)")
                            Text("Invented from the ingredients on your bar.").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                        }
                        ForEach(scanned, id: \.1.id) { row, r in savedRow(row, r) }
                    }
                    if !mine.isEmpty {
                        SectionHeader(title: "Hope's recipes", trailing: "\(mine.count)")
                        ForEach(mine, id: \.1.id) { row, r in savedRow(row, r) }
                    }
                    SectionHeader(title: "Classics", trailing: "\(RecipeBook.classics.count) drinks")
                    ForEach(RecipeBook.classics) { r in
                        Button { picked = r } label: { RecipeRow(recipe: r, best: stats.personalBest(r.id)) }
                            .buttonStyle(.plain)
                    }
    }

    private func savedRow(_ row: SavedRecipe, _ r: Recipe) -> some View {
        Button { picked = r } label: { RecipeRow(recipe: r, best: stats.personalBest(r.id)) }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    DrinkPhotoStore.delete(r.photo)
                    context.delete(row)
                    try? context.save()
                }
            }
    }
}

/// The toggle at the top of the Recipes tab: the recipe list, or Bar Scan's camera.
struct PageToggle: View {
    @Binding var page: RecipesView.Page
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 4) {
            ForEach(RecipesView.Page.allCases, id: \.self) { p in
                let on = page == p
                Button { withAnimation(.easeOut(duration: 0.2)) { page = p } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: p == .recipes ? "list.bullet" : "camera.viewfinder").font(.system(size: 12, weight: .light))
                        Text(p.rawValue).font(.caps(11)).tracking(2).textCase(.uppercase)
                    }
                    .foregroundStyle(on ? Color.black : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if on { Capsule().fill(Theme.gold).matchedGeometryEffect(id: "page", in: ns) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Theme.panel))
        .overlay(Capsule().stroke(Theme.stroke))
    }
}

/// A Bar Scan drink's generated photo, or nil when the recipe has none.
struct RecipePhoto: View {
    let recipe: Recipe
    @State private var image: UIImage?
    @State private var loading = false
    var body: some View {
        // Takes the size it's given and fills it, cropping the photo rather than leaving gaps.
        Color.clear.overlay {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else if loading && recipe.isClassic {
                // A classic's first photo is being made (a minute or so, once for everyone).
                ProgressView().tint(Theme.gold).controlSize(.small)
            }
        }
        .clipped()
        .task(id: "\(recipe.photo ?? "")|\(recipe.photoURL ?? "")") {
            loading = true
            let data = await DrinkPhotoStore.photo(for: recipe)
            loading = false
            withAnimation(.easeOut(duration: 0.35)) { image = data.flatMap(UIImage.init(data:)) }
        }
    }
}

struct RecipeRow: View {
    var recipe: Recipe
    var best: Int
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panelRaised)
                Image(systemName: recipe.style.lowercased().contains("stir") ? "wineglass" : "wineglass.fill")
                    .font(.brand(22, .regular)).foregroundStyle(Theme.cyan)
                if recipe.photo != nil || recipe.photoURL != nil { RecipePhoto(recipe: recipe) }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name.uppercased()).font(.display(22)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                if recipe.isBarScan {
                    Text("Bar Scan · from your bar").capsLabel(Theme.gold, size: 9)
                }
                Text(recipe.style).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                Text("\(recipe.steps.count) steps · \(recipe.measuredSteps) measured · \(Oz.label(recipe.totalOz))")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textFaint)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(best > 0 ? "\(best)" : "–").font(.display(30)).foregroundStyle(best > 0 ? Theme.scoreColor(best) : Theme.textFaint)
                Text("best").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textDim)
            }
        }
        .padding(12)
        .frame(minHeight: 76)
        .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius + 4).stroke(Theme.stroke))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the recipe")
    }
}

struct RecipeDetailSheet: View {
    let recipe: Recipe
    let personalBest: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var session: SessionViewModel?
    /// The recipe with a photo it got back while the sheet was open.
    @State private var healed: Recipe?
    @State private var healing = false
    @State private var healError: String?

    private var shown: Recipe { healed ?? recipe }
    private var needsPhoto: Bool { recipe.isBarScan && shown.photo == nil && shown.photoURL == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if shown.photo != nil || shown.photoURL != nil || healing || healError != nil {
                    ZStack {
                        Theme.panel
                        if healing {
                            VStack(spacing: 10) {
                                ProgressView().tint(Theme.gold)
                                Text("Bringing back the photo…").capsLabel(Theme.textDim, size: 10)
                            }
                        } else if let healError {
                            VStack(spacing: 10) {
                                Text(healError).font(.system(size: 13)).foregroundStyle(Theme.pink).multilineTextAlignment(.center)
                                Button("Try again") { Task { await heal() } }
                                    .font(.caps(10)).tracking(2).foregroundStyle(Theme.gold).frame(minHeight: 44)
                            }
                            .padding(20)
                        } else {
                            RecipePhoto(recipe: shown)
                        }
                    }
                    .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius + 6, style: .continuous))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name.uppercased()).font(.display(38)).foregroundStyle(Theme.text)
                    Text(recipe.style).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
                    if let b = recipe.blurb {
                        Text(b).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    }
                }
                if recipe.isBarScan {
                    Text("Bar Scan creation · invented from your ingredients").capsLabel(Theme.gold, size: 10)
                    GlassRecommendation(pick: GlassGuide.recommend(recipe))
                    StatTile(label: "Garnish", value: recipe.garnish.isEmpty ? "–" : recipe.garnish)
                } else {
                    HStack(spacing: 10) {
                        StatTile(label: "Glass", value: recipe.glass.isEmpty ? "–" : recipe.glass)
                        StatTile(label: "Garnish", value: recipe.garnish.isEmpty ? "–" : recipe.garnish)
                    }
                }
                SectionHeader(title: "Build", trailing: personalBest > 0 ? "best \(personalBest)" : "")
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 10) {
                        NumberBadge(n: i + 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.instruction).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(step.measured ? "measured by camera" : step.kind == .pour ? "jigger · tap Done" : "tap Done").font(.system(size: 12, weight: .regular))
                                .foregroundStyle(step.measured ? Theme.lime : Theme.textFaint)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 34)
                }
                Card {
                    Text("Practise with water first if you like. Hope measures pours from your bottle tilt, shakes from the tin's travel and stirs from your spoon hand.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                }
                PrimaryButton(title: "Build it with Hope", symbol: "play.fill") {
                    session = SessionViewModel(plan: .recipe(recipe), settings: .load(), personalBest: personalBest)
                }
            }
            .padding(20)
        }
        .background(LuxeBackground())
        .task { if needsPhoto { await heal() } }
        .presentationDetents([.large])
        .fullScreenCover(item: $session, onDismiss: { dismiss() }) { m in SessionView(model: m) }
    }

    /// A saved Bar Scan drink without a photo (the first build could lose it) gets one back: the server returns a
    /// photo it already has for the drink, or renders a new one, and it's stored with the saved recipe.
    private func heal() async {
        guard !healing else { return }
        healing = true
        healError = nil
        defer { healing = false }
        let refs = BarScan.references(forGlass: recipe.glass).compactMap(BurstCamera.reference)
        do {
            let (jpeg, url) = try await MixologyAPI().drinkImage(for: recipe, references: refs, restore: true)
            var r = recipe
            r.photo = DrinkPhotoStore.save(jpeg, for: r.id)
            r.photoURL = url
            let id = r.id
            if let row = try? context.fetch(FetchDescriptor<SavedRecipe>(predicate: #Predicate { $0.id == id })).first {
                row.data = (try? JSONEncoder().encode(r)) ?? row.data
                try? context.save()
            }
            withAnimation(.easeOut(duration: 0.4)) { healed = r }
        } catch {
            healError = error.localizedDescription
        }
    }
}

struct AskHopeSheet: View {
    var onCreated: (Recipe) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var prompt = ""
    @State private var busy = false
    @State private var error: String?
    private let ideas = ["Paloma", "Espresso martini", "A smoky mezcal sour", "Something gin and cucumber", "Low-ABV spritz"]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("What are we making?").font(.display(32)).foregroundStyle(Theme.text)
                TextField("e.g. a bourbon smash", text: $prompt, axis: .vertical)
                    .font(.system(size: 17))
                    .padding(12).frame(minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: Theme.radius + 4).fill(Theme.panel))
                    .submitLabel(.go)
                    .onSubmit { Task { await create() } }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ideas, id: \.self) { idea in
                            Button { prompt = idea } label: {
                                Text(idea).font(.system(size: 14, weight: .regular)).foregroundStyle(Theme.text)
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(Capsule().fill(Theme.chip))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let error { Text(error).font(.system(size: 14)).foregroundStyle(Theme.pink) }
                Spacer()
                if busy {
                    HStack(spacing: 10) { ProgressView().tint(Theme.lime); Text("Hope is writing your spec…").foregroundStyle(Theme.textDim) }
                        .frame(maxWidth: .infinity, minHeight: 52)
                } else {
                    PrimaryButton(title: "Write the recipe", symbol: "sparkles") { Task { await create() } }
                        .disabled(prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                        .opacity(prompt.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                }
            }
            .padding(20)
            .background(LuxeBackground())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.frame(minHeight: 44) } }
        }
        .presentationDetents([.medium, .large])
    }

    private func create() async {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let r = try await MixologyAPI().recipe(request: text)
            context.insert(SavedRecipe(r))
            try? context.save()
            dismiss()
            onCreated(r)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
