import SwiftUI

/// Edits any house spec. Off a team it saves straight to this phone; a team lead reviews the
/// changes and sends them to the team.
struct SpecEditorView: View {
    let drink: HouseDrink

    /// Editor rows carry their own ids so deleting and reordering in the list is safe, and remember
    /// what they started as so an edited line can be marked.
    struct IngredientRow: Identifiable {
        let id = UUID()
        var ingredient: HouseIngredient
        var original: HouseIngredient? = nil
        var edited: Bool { original != ingredient }
    }
    struct StepRow: Identifiable {
        let id = UUID()
        var text: String
        var original: String? = nil
        var edited: Bool { original != text }
    }
    struct PrepRow: Identifiable {
        let id = UUID()
        var name: String
        var text: String
        var original: (name: String, text: String)? = nil
        var edited: Bool { original?.name != name || original?.text != text }
    }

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
    @State private var editMode: EditMode = .inactive
    @State private var team = TeamStore.shared
    @State private var edits = RecipeEdits.shared
    @Environment(\.dismiss) private var dismiss

    init(drink: HouseDrink) {
        self.drink = drink
        _menu = State(initialValue: drink.menu)
        _rows = State(initialValue: drink.ingredients.map { IngredientRow(ingredient: $0, original: $0) })
        _steps = State(initialValue: drink.steps.map { StepRow(text: $0, original: $0) })
        _glass = State(initialValue: drink.glass)
        _ice = State(initialValue: drink.ice)
        _garnish = State(initialValue: drink.garnish)
        _batch = State(initialValue: drink.batch)
        _prep = State(initialValue: drink.components.map {
            let text = $0.lines.joined(separator: "\n")
            return PrepRow(name: $0.name, text: text, original: ($0.name, text))
        })
    }

    /// Off a team, edits save on this phone with no review step.
    private var local: Bool { team.team == nil }

    private var spec: DrinkSpec {
        DrinkSpec(ingredients: rows.map(\.ingredient), glass: glass, ice: ice, garnish: garnish, steps: steps.map(\.text),
                  menu: menu, batch: batch,
                  components: prep.map { HouseComponent(name: $0.name, lines: $0.text.components(separatedBy: "\n")) })
    }
    private var changes: [SpecChange] { SpecDiff.changes(from: DrinkSpec(drink), to: spec) }
    private var reordering: Bool { editMode.isEditing }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        TextField("Menu line", text: $menu, axis: .vertical)
                            .font(.system(size: 15)).foregroundStyle(Theme.text)
                        if menu != drink.menu { EditedTag() }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(RowSurface(edited: menu != drink.menu))
                } header: { CardHeader("Menu line") }

                Section {
                    ForEach($rows) { $r in
                        HStack(spacing: 12) {
                            TextField("1.5 oz", text: $r.ingredient.amount)
                                .font(.brand(15, .medium)).foregroundStyle(Theme.gold)
                                .frame(width: 64)
                            TextField("Ingredient", text: $r.ingredient.item)
                                .font(.system(size: 16)).foregroundStyle(Theme.text)
                            if r.edited { EditedTag() }
                            if !reordering { lineMenu($r.ingredient, id: r.id) }
                        }
                        .frame(minHeight: 44)
                        .listRowBackground(RowSurface(edited: r.edited))
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
                    addButton("Add ingredient") { rows.append(IngredientRow(ingredient: HouseIngredient(amount: "", item: ""))) }
                } header: { CardHeader("Ingredients") } footer: {
                    CardFooter("Swipe a line left to remove it. The slider marks batch lines and what goes in first or on top.")
                }

                Section {
                    field("Glass", $glass, original: drink.glass)
                    field("Ice", $ice, original: drink.ice)
                    field("Garnish", $garnish, original: drink.garnish)
                    field("Batch", $batch, original: drink.batch, prompt: "e.g. 2 oz batch")
                } header: { CardHeader("Serve") }

                Section {
                    ForEach($steps) { $st in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\((steps.firstIndex { $0.id == st.id } ?? 0) + 1)")
                                .font(.brand(14, .medium)).foregroundStyle(Theme.gold).frame(width: 18, alignment: .leading)
                            TextField("Step", text: $st.text, axis: .vertical)
                                .font(.system(size: 15)).foregroundStyle(Theme.text)
                            if st.edited { EditedTag() }
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(RowSurface(edited: st.edited))
                    }
                    .onDelete { steps.remove(atOffsets: $0) }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                    addButton("Add step") { steps.append(StepRow(text: "")) }
                } header: { CardHeader("Build") }

                Section {
                    ForEach($prep) { $p in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                TextField("Name, e.g. Black Tea Syrup", text: $p.name)
                                    .font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                                TextField("One line per step or ingredient", text: $p.text, axis: .vertical)
                                    .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                            }
                            if p.edited { EditedTag() }
                        }
                        .padding(.vertical, 8)
                        .listRowBackground(RowSurface(edited: p.edited))
                    }
                    .onDelete { prep.remove(atOffsets: $0) }
                    .onMove { prep.move(fromOffsets: $0, toOffset: $1) }
                    addButton("Add prep recipe") { prep.append(PrepRow(name: "", text: "")) }
                } header: { CardHeader("Prep") } footer: {
                    CardFooter("Syrups, foams, infusions and garnishes. Start a new line for each step.")
                }

                if local && edits.isEdited(drink.id) {
                    Section {
                        Button(role: .destructive) { confirmReset = true } label: {
                            Text("Reset to the printed book").font(.system(size: 15)).foregroundStyle(Theme.pink)
                        }
                        .frame(minHeight: 44)
                        .listRowBackground(RowSurface(edited: false))
                    } footer: { CardFooter("Undo every change you've made to \(drink.name) on this phone.") }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .listRowSeparatorTint(Color.white.opacity(0.07))
            .environment(\.defaultMinListRowHeight, 52)
            .environment(\.editMode, $editMode)
            .tint(Theme.gold)
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(drink.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text("Editing").font(.caps(10)).tracking(2.4).textCase(.uppercase).foregroundStyle(Theme.gold)
                        HeaderTitle(title: drink.name)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Editing \(drink.name)")
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarLeading) {
                    RoundIconButton(symbol: "xmark", label: "Cancel editing") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    RoundIconButton(symbol: reordering ? "checkmark" : "arrow.up.arrow.down",
                                    label: reordering ? "Done reordering" : "Reorder lines") {
                        withAnimation { editMode = reordering ? .inactive : .active }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar {
                    if changes.isEmpty {
                        QuietPill(title: "No changes yet")
                    } else {
                        GoldActionButton(title: saveTitle, symbol: local ? "checkmark" : "arrow.right") {
                            if local {
                                edits.save(spec, for: drink.id)
                                dismiss()
                            } else {
                                reviewing = true
                            }
                        }
                    }
                    Text(hint).font(.system(size: 12)).foregroundStyle(Theme.textFaint)
                        .multilineTextAlignment(.center)
                }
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
        let what = "\(n) \(n == 1 ? "change" : "changes")"
        return local ? "Save \(what)" : "Review \(what)"
    }

    private var hint: String {
        if changes.isEmpty { return local ? "Edit any line above to change your book" : "Edit any line above to send an update" }
        return local ? "Saves to the book on this phone" : "You can check it before it goes to the team"
    }

    /// Batch line, where it goes, and remove.
    private func lineMenu(_ i: Binding<HouseIngredient>, id: UUID) -> some View {
        Menu {
            Toggle("Part of the batch", isOn: i.batched)
            Picker("Goes in", selection: i.stage) {
                Text("The tin").tag(HouseIngredient.Stage.tin)
                Text("The glass first").tag(HouseIngredient.Stage.glassFirst)
                Text("On top").tag(HouseIngredient.Stage.top)
            }
            Divider()
            Button(role: .destructive) { rows.removeAll { $0.id == id } } label: { Label("Remove line", systemImage: "trash") }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15))
                .foregroundStyle(i.wrappedValue.batched || i.wrappedValue.stage != .tin ? Theme.gold : Theme.textFaint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Line options, now \(i.wrappedValue.placement)")
    }

    private func field(_ label: String, _ text: Binding<String>, original: String, prompt: String? = nil) -> some View {
        let edited = text.wrappedValue != original
        return HStack(spacing: 12) {
            Text(label).font(.system(size: 14)).foregroundStyle(Theme.textDim).frame(width: 72, alignment: .leading)
            TextField(label, text: text, prompt: Text(prompt ?? label).foregroundColor(Theme.textFaint))
                .font(.system(size: 16)).foregroundStyle(Theme.text)
            if edited { EditedTag() }
        }
        .frame(minHeight: 44)
        .listRowBackground(RowSurface(edited: edited))
    }

    private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus").font(.system(size: 15)).foregroundStyle(Theme.gold)
        }
        .frame(minHeight: 44)
        .listRowBackground(RowSurface(edited: false))
        .moveDisabled(true)
        .deleteDisabled(true)
    }
}

// MARK: - Editor pieces

/// A card row's surface; an edited line gets a gold edge.
private struct RowSurface: View {
    var edited: Bool
    var body: some View {
        Theme.panel.overlay {
            if edited {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.gold.opacity(0.55), lineWidth: 1)
                    .padding(2)
            }
        }
    }
}

/// The small "Edited" tag on a changed line.
struct EditedTag: View {
    var body: some View {
        Text("Edited")
            .font(.caps(9)).tracking(1.6).textCase(.uppercase)
            .foregroundStyle(Theme.gold)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(Theme.gold.opacity(0.16)))
            .fixedSize()
            .accessibilityLabel("Edited")
    }
}

/// Gold caps over a card, in place of the grey list header.
private struct CardHeader: View {
    var title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.caps(11)).tracking(2.6).textCase(.uppercase).foregroundStyle(Theme.gold)
            .padding(.leading, -4).padding(.bottom, 2)
    }
}

private struct CardFooter: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Theme.textFaint).textCase(nil)
            .padding(.leading, -4)
    }
}

/// A solid bar under the content for the screen's main action, so the button never floats over a field.
struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 8) { content }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.bg.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }
}

/// The solid gold main action.
struct GoldActionButton: View {
    var title: String
    var symbol: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(.caps(12)).tracking(2).textCase(.uppercase)
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)) }
            }
            .foregroundStyle(Color(hex: 0x0A0906))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Theme.gold))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The main action while there's nothing to do yet: grey, outlined and still readable.
struct QuietPill: View {
    var title: String
    var body: some View {
        Text(title).font(.caps(12)).tracking(2).textCase(.uppercase)
            .foregroundStyle(Theme.textDim)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
            .accessibilityAddTraits(.isButton)
            .accessibilityRemoveTraits(.isStaticText)
            .accessibilityValue("Dimmed")
    }
}

// MARK: - Review

/// "Review change": the found changes, an optional reason, and send.
struct PublishReviewView: View {
    let drink: HouseDrink
    let spec: DrinkSpec
    let changes: [SpecChange]
    var onDone: () -> Void
    @State private var store = TeamStore.shared
    @State private var note = ""
    @State private var sending = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    private var others: Int { max(store.members.count - 1, 0) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    DrinkThumb(drink: drink, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(drink.name).font(.brand(22)).foregroundStyle(Theme.text)
                        Text(store.team.map { "Goes to everyone on \($0.name)" } ?? "Goes to your team")
                            .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    }
                }
                .padding(.top, 10)
                .accessibilityElement(children: .combine)

                ChangeList(changes: changes).padding(.top, 14)

                VStack(alignment: .leading, spacing: 10) {
                    (Text("Why ").foregroundColor(Theme.gold) + Text("· optional").foregroundColor(Theme.textFaint))
                        .font(.caps(11)).tracking(2.6).textCase(.uppercase)
                    TextField("", text: $note, prompt: Text("Less bitter for the winter menu").foregroundColor(Theme.textFaint), axis: .vertical)
                        .lineLimit(2...4)
                        .font(.system(size: 16)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.stroke))
                        .accessibilityLabel("Why, optional")
                }
                .padding(.top, 14)

                if let failure { SendErrorBanner(detail: failure) }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: others == 0 ? "person.badge.plus" : "bell")
                        .font(.system(size: 14)).foregroundStyle(Theme.textFaint)
                    Text(others == 0
                         ? "No one else is on the team yet. The change saves to your book now, and teammates see it when they join with your code."
                         : "\(others) \(others == 1 ? "teammate gets" : "teammates get") an alert listing these changes.")
                        .font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LuxeBackground())
        .screenTitle("Review change")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionBar {
                GoldActionButton(title: sendTitle, symbol: sending ? nil : "paperplane") { send() }
                    .disabled(sending)
                    .opacity(sending ? 0.7 : 1)
                Button("Keep editing") { dismiss() }
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
        }
    }

    private var sendTitle: String {
        if sending { return "Sending…" }
        if failure != nil { return "Send again" }
        return others == 0 ? "Save change" : "Save and notify \(others)"
    }

    private func send() {
        Task {
            sending = true
            failure = nil
            store.error = nil
            let ok = await store.publish(drink: drink, spec: spec, changes: changes, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
            sending = false
            if ok { onDone() } else { failure = store.error ?? "" }
        }
    }
}

/// A clear failure message with what to do next, never a bare system word like "cancelled".
private struct SendErrorBanner: View {
    var detail: String

    /// The server's own reason is worth showing; generic network words are not.
    private var reason: String? {
        let d = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = d.lowercased()
        let noise = ["cancelled", "canceled", "the request timed out.", "the network connection was lost.",
                     "the internet connection appears to be offline."]
        return d.isEmpty || noise.contains(lower) ? nil : d
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 16)).foregroundStyle(Theme.pink)
            VStack(alignment: .leading, spacing: 2) {
                Text("Couldn't send the change").font(.system(size: 15)).foregroundStyle(Theme.text)
                Text("Your edits are still here. Check your connection and send again.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                if let reason {
                    Text(reason).font(.system(size: 12)).foregroundStyle(Theme.textFaint).padding(.top, 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.pink.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.pink.opacity(0.4)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
