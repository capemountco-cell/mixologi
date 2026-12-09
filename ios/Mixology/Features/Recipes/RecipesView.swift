import SwiftUI
import SwiftData

struct RecipesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedRecipe.createdAt, order: .reverse) private var saved: [SavedRecipe]
    @Query private var sessions: [BarSession]
    @State private var picked: Recipe?
    @State private var asking = false

    private var stats: Stats { Stats(sessions: sessions.map(\.snapshot)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("RECIPES").font(.display(40)).foregroundStyle(Theme.text)
                        Text("Build a drink step by step while Hope measures every pour, shake and stir.")
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
                    }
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

                    let mine = saved.compactMap { s in s.recipe.map { (s, $0) } }
                    if !mine.isEmpty {
                        SectionHeader(title: "Hope's recipes", trailing: "\(mine.count)")
                        ForEach(mine, id: \.1.id) { row, r in
                            Button { picked = r } label: { RecipeRow(recipe: r, best: stats.personalBest(r.id)) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Delete", systemImage: "trash", role: .destructive) { context.delete(row); try? context.save() }
                                }
                        }
                    }
                    SectionHeader(title: "Classics", trailing: "\(RecipeBook.classics.count) drinks")
                    ForEach(RecipeBook.classics) { r in
                        Button { picked = r } label: { RecipeRow(recipe: r, best: stats.personalBest(r.id)) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(LuxeBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $picked) { r in RecipeDetailSheet(recipe: r, personalBest: stats.personalBest(r.id)) }
            .sheet(isPresented: $asking) { AskHopeSheet { r in picked = r } }
        }
    }
}

struct RecipeRow: View {
    var recipe: Recipe
    var best: Int
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: recipe.style.lowercased().contains("stir") ? "wineglass" : "wineglass.fill")
                .font(.brand(22, .regular)).foregroundStyle(Theme.cyan)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name.uppercased()).font(.display(22)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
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
    @State private var session: SessionViewModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Capsule().fill(Theme.chip).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name.uppercased()).font(.display(38)).foregroundStyle(Theme.text)
                    Text(recipe.style).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
                }
                HStack(spacing: 10) {
                    StatTile(label: "Glass", value: recipe.glass.isEmpty ? "–" : recipe.glass)
                    StatTile(label: "Garnish", value: recipe.garnish.isEmpty ? "–" : recipe.garnish)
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
        .presentationDetents([.large])
        .fullScreenCover(item: $session, onDismiss: { dismiss() }) { m in SessionView(model: m) }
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
