import SwiftUI

/// Edits any house spec. Off a team it saves straight to this phone; a team lead reviews the
/// changes and sends them to the team.
struct SpecEditorView: View {
    let drink: HouseDrink

    /// Editor rows carry their own ids so deleting and reordering in the list is safe.
    struct IngredientRow: Identifiable { let id = UUID(); var ingredient: HouseIngredient }
    struct StepRow: Identifiable { let id = UUID(); var text: String }
    struct PrepRow: Identifiable { let id = UUID(); var name: String; var text: String }

    @State private var menu: String
    @State private var rows: [IngredientRow]
    @State private var steps: [StepRow]
    @State private var glass: String
    @State private var ice: String
    @State private var garnish: String
    @State private var batch: String
    @State private var prep: [PrepRow]
    @State private var reviewing = false
    @State private var confirmReset = false
    @State private var team = TeamStore.shared
    @State private var edits = RecipeEdits.shared
    @Environment(\.dismiss) private var dismiss

    init(drink: HouseDrink) {
        self.drink = drink
        _menu = State(initialValue: drink.menu)
        _rows = State(initialValue: drink.ingredients.map { IngredientRow(ingredient: $0) })
        _steps = State(initialValue: drink.steps.map { StepRow(text: $0) })
        _glass = State(initialValue: drink.glass)
        _ice = State(initialValue: drink.ice)
        _garnish = State(initialValue: drink.garnish)
        _batch = State(initialValue: drink.batch)
        _prep = State(initialValue: drink.components.map { PrepRow(name: $0.name, text: $0.lines.joined(separator: "\n")) })
    }

    /// Off a team, edits save on this phone with no review step.
    private var local: Bool { team.team == nil }

    private var spec: DrinkSpec {
        DrinkSpec(ingredients: rows.map(\.ingredient), glass: glass, ice: ice, garnish: garnish, steps: steps.map(\.text),
                  menu: menu, batch: batch,
                  components: prep.map { HouseComponent(name: $0.name, lines: $0.text.components(separatedBy: "\n")) })
    }
    private var changes: [SpecChange] { SpecDiff.changes(from: DrinkSpec(drink), to: spec) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Menu line", text: $menu, axis: .vertical)
                } header: { Text("Menu line") }

                Section {
                    ForEach($rows) { $r in
                        HStack(spacing: 10) {
                            TextField("1.5 oz", text: $r.ingredient.amount)
                                .frame(width: 84)
                                .foregroundStyle(Theme.gold)
                            TextField("Ingredient", text: $r.ingredient.item)
                            placementMenu($r.ingredient)
                        }
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
                    Button { rows.append(IngredientRow(ingredient: HouseIngredient(amount: "", item: ""))) } label: {
                        Label("Add ingredient", systemImage: "plus")
                    }
                } header: { Text("Ingredients") } footer: {
                    Text("Swipe left to remove. Tap Edit to reorder. The slider button marks batch lines and what goes in the glass first or on top.")
                }

                Section {
                    labelled("Glass", $glass)
                    labelled("Ice", $ice)
                    labelled("Garnish", $garnish)
                    labelled("Batch", $batch, prompt: "e.g. 2 oz batch")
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

                Section {
                    ForEach($prep) { $p in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Name, e.g. Black Tea Syrup", text: $p.name).font(.system(size: 16, weight: .medium))
                            TextField("One line per step or ingredient", text: $p.text, axis: .vertical)
                                .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { prep.remove(atOffsets: $0) }
                    .onMove { prep.move(fromOffsets: $0, toOffset: $1) }
                    Button { prep.append(PrepRow(name: "", text: "")) } label: { Label("Add prep recipe", systemImage: "plus") }
                } header: { Text("Prep") } footer: { Text("Syrups, foams, infusions and garnishes. Start a new line for each step.") }

                if local && edits.isEdited(drink.id) {
                    Section {
                        Button("Reset to the printed book", role: .destructive) { confirmReset = true }
                    } footer: { Text("Undo every change you've made to \(drink.name) on this phone.") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(drink.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: saveTitle, symbol: local ? "checkmark" : "arrow.right") {
                    if local {
                        edits.save(spec, for: drink.id)
                        dismiss()
                    } else {
                        reviewing = true
                    }
                }
                .disabled(changes.isEmpty)
                .opacity(changes.isEmpty ? 0.5 : 1)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
            .navigationDestination(isPresented: $reviewing) {
                PublishReviewView(drink: drink, spec: spec, changes: changes) { dismiss() }
            }
            .confirmationDialog("Reset \(drink.name) to the printed book?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    edits.reset(drink.id)
                    dismiss()
                }
            }
        }
    }

    private var saveTitle: String {
        let n = changes.count
        if n == 0 { return "No changes yet" }
        let what = "\(n) \(n == 1 ? "change" : "changes")"
        return local ? "Save \(what)" : "Review \(what)"
    }

    /// Batch line, and whether it goes in the tin, the glass first, or on top.
    private func placementMenu(_ i: Binding<HouseIngredient>) -> some View {
        Menu {
            Toggle("Part of the batch", isOn: i.batched)
            Picker("Goes in", selection: i.stage) {
                Text("The tin").tag(HouseIngredient.Stage.tin)
                Text("The glass first").tag(HouseIngredient.Stage.glassFirst)
                Text("On top").tag(HouseIngredient.Stage.top)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(i.wrappedValue.batched || i.wrappedValue.stage != .tin ? Theme.gold : Theme.textFaint)
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("Batch and placement, now \(i.wrappedValue.placement)")
    }

    private func labelled(_ label: String, _ text: Binding<String>, prompt: String? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textDim).frame(width: 70, alignment: .leading)
            TextField(prompt ?? label, text: text)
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
