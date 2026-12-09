import SwiftUI

/// A team lead edits a house spec, reviews exactly what changed, then sends it to the team.
struct SpecEditorView: View {
    let drink: HouseDrink

    /// Editor rows carry their own ids so deleting and reordering in the list is safe.
    struct IngredientRow: Identifiable { let id = UUID(); var ingredient: HouseIngredient }
    struct StepRow: Identifiable { let id = UUID(); var text: String }

    @State private var rows: [IngredientRow]
    @State private var steps: [StepRow]
    @State private var glass: String
    @State private var ice: String
    @State private var garnish: String
    @State private var reviewing = false
    @Environment(\.dismiss) private var dismiss

    init(drink: HouseDrink) {
        self.drink = drink
        _rows = State(initialValue: drink.ingredients.map { IngredientRow(ingredient: $0) })
        _steps = State(initialValue: drink.steps.map { StepRow(text: $0) })
        _glass = State(initialValue: drink.glass)
        _ice = State(initialValue: drink.ice)
        _garnish = State(initialValue: drink.garnish)
    }

    private var spec: DrinkSpec {
        DrinkSpec(ingredients: rows.map(\.ingredient), glass: glass, ice: ice, garnish: garnish, steps: steps.map(\.text))
    }
    private var changes: [SpecChange] { SpecDiff.changes(from: DrinkSpec(drink), to: spec) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($rows) { $r in
                        HStack(spacing: 10) {
                            TextField("1.5 oz", text: $r.ingredient.amount)
                                .frame(width: 84)
                                .foregroundStyle(Theme.gold)
                            TextField("Ingredient", text: $r.ingredient.item)
                        }
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
                    Button { rows.append(IngredientRow(ingredient: HouseIngredient(amount: "", item: ""))) } label: {
                        Label("Add ingredient", systemImage: "plus")
                    }
                } header: { Text("Ingredients") } footer: { Text("Swipe left to remove. Tap Edit to reorder.") }

                Section {
                    labelled("Glass", $glass)
                    labelled("Ice", $ice)
                    labelled("Garnish", $garnish)
                } header: { Text("Serve") }

                Section {
                    ForEach($steps) { $st in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\((steps.firstIndex { $0.id == st.id } ?? 0) + 1)").font(.brand(13, .medium)).foregroundStyle(Theme.gold).frame(width: 18)
                            TextField("Step", text: $st.text, axis: .vertical)
                        }
                    }
                    .onDelete { steps.remove(atOffsets: $0) }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                    Button { steps.append(StepRow(text: "")) } label: { Label("Add step", systemImage: "plus") }
                } header: { Text("Build") }
            }
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .navigationTitle(drink.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: changes.isEmpty ? "No changes yet" : "Review \(changes.count) \(changes.count == 1 ? "change" : "changes")",
                              symbol: "arrow.right") { reviewing = true }
                    .disabled(changes.isEmpty)
                    .opacity(changes.isEmpty ? 0.5 : 1)
                    .padding(.horizontal, 20).padding(.bottom, 8)
            }
            .navigationDestination(isPresented: $reviewing) {
                PublishReviewView(drink: drink, spec: spec, changes: changes) { dismiss() }
            }
        }
    }

    private func labelled(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textDim).frame(width: 70, alignment: .leading)
            TextField(label, text: text)
        }
    }
}

/// "Send this change to the team?": the found changes, an optional reason, and send.
struct PublishReviewView: View {
    let drink: HouseDrink
    let spec: DrinkSpec
    let changes: [SpecChange]
    var onDone: () -> Void
    @State private var store = TeamStore.shared
    @State private var note = ""
    @State private var sending = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Editing · \(drink.name)").capsLabel(Theme.gold)
                Text("Send this change to the team?").font(.display(28)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                ChangeList(changes: changes)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Why (optional)").capsLabel(Theme.textDim, size: 10)
                    TextField("", text: $note, prompt: Text("Less bitter for the winter menu").foregroundColor(Theme.textFaint), axis: .vertical)
                        .lineLimit(2...4)
                        .font(.system(size: 16)).foregroundStyle(Theme.text)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke))
                }
                let others = max(store.members.count - 1, 0)
                Text(others == 0 ? "No one else is on the team yet. Share your code from the Team screen."
                                 : "\(others) \(others == 1 ? "teammate gets" : "teammates get") an alert listing these changes.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                if let e = store.error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.pink) }
                PrimaryButton(title: sending ? "Sending…" : (others == 0 ? "Save change" : "Save and notify \(others)"), symbol: "paperplane") {
                    Task {
                        sending = true
                        let ok = await store.publish(drink: drink, spec: spec, changes: changes, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
                        sending = false
                        if ok { onDone() }
                    }
                }
                .disabled(sending)
            }
            .padding(20)
        }
        .background(LuxeBackground())
        .navigationBarTitleDisplayMode(.inline)
    }
}
