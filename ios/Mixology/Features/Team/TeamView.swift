import SwiftUI
import CoreImage.CIFilterBuiltins

/// Team: the join code and QR, recipe alerts, the "What changed" feed and who's on the team.
struct TeamView: View {
    /// True when shown as the lead's Team tab (no close button).
    var asTab = false
    /// True when pushed inside another screen's navigation (keeps the tab bar; system back button).
    var embedded = false
    @State private var store = TeamStore.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TeamStore.alertsKey) private var alertsOn = true
    @AppStorage(SettingsKey.name) private var name = ""
    @State private var codeField = ""
    @State private var teamName = ""
    @State private var editing: HouseDrink?
    @State private var pickingDrink = false
    @State private var confirmLeave = false

    var body: some View {
        MaybeStack(embedded: embedded) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if embedded {
                        Text(store.team?.name ?? "Your bar").capsLabel(Theme.gold, size: 10)
                            .frame(maxWidth: .infinity)
                    } else {
                        ScreenHeader(title: "Team", subtitle: store.team?.name ?? "Your bar") {
                            if !asTab { RoundIconButton(symbol: "xmark", label: "Close") { dismiss() } }
                        } trailing: { EmptyView() }
                        .padding(.bottom, 8)
                    }
                    if let team = store.team { joined(team) } else { notJoined }
                    if let e = store.error {
                        Text(e).font(.system(size: 14)).foregroundStyle(Theme.pink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
                .padding(.bottom, 30)
            }
            .background(LuxeBackground())
            .toolbar(embedded ? .visible : .hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .screenTitle("Team", when: embedded)
            .refreshable { await store.refresh(alerting: false) }
            .task {
                if let c = store.joinCode { codeField = c; store.joinCode = nil }
                await store.refresh(alerting: false)
            }
            .navigationDestination(for: String.self) { id in
                if let c = store.changes.first(where: { $0.id == id }) { ChangeDetailView(change: c) }
            }
            .sheet(isPresented: $pickingDrink) {
                DrinkPicker { d in pickingDrink = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editing = d } }
            }
            .sheet(item: $editing) { d in SpecEditorView(drink: d) }
            .confirmationDialog("Leave \(store.team?.name ?? "this team")?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave team", role: .destructive) { Task { await store.leave() } }
            } message: {
                Text("You'll stop getting recipe changes. The house book goes back to the printed specs.")
            }
        }
    }

    // MARK: Not on a team yet

    private var notJoined: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Join your bar's team so every spec change reaches you, showing exactly what changed.")
                .font(.system(size: 16, weight: .light)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            field("Your name", text: $name, prompt: "What the team sees")

            VStack(alignment: .leading, spacing: 12) {
                Text("Join a team").capsLabel(Theme.gold)
                field("Team code", text: $codeField, prompt: "BDH-7Q2", caps: true)
                PrimaryButton(title: store.loading ? "Joining…" : "Join", symbol: "person.badge.plus") {
                    Task { await store.join(code: codeField) }
                }
                .disabled(TeamCode.normalise(codeField) == nil || store.loading)
                .opacity(TeamCode.normalise(codeField) == nil ? 0.5 : 1)
                Text("Or scan your lead's QR with the iPhone camera.").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
            }
            .padding(16).glass(22)

            VStack(alignment: .leading, spacing: 12) {
                Text("Start a team").capsLabel(Theme.gold)
                field("Bar name", text: $teamName, prompt: "The Black Door")
                Button {
                    Task { await store.create(teamName: teamName.isEmpty ? HouseBook.title : teamName) }
                } label: {
                    Text("Start as team lead").font(.caps(12)).tracking(2.4).textCase(.uppercase)
                        .foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 50)
                        .overlay(Capsule().stroke(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .disabled(store.loading)
                Text("Leads can change specs. Everyone else gets the change.").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
            }
            .padding(16).glass(22)
        }
    }

    // MARK: On a team

    @ViewBuilder
    private func joined(_ team: TeamStore.Team) -> some View {
        if let other = TeamCode.normalise(codeField), other != team.code {
            VStack(alignment: .leading, spacing: 10) {
                Text("Switch to team \(other)?").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                Text("You'll leave \(team.name).").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                HStack {
                    Button("Not now") { codeField = "" }.foregroundStyle(Theme.textDim).frame(minHeight: 44)
                    Spacer()
                    Button("Join \(other)") { Task { await store.join(code: other); codeField = "" } }
                        .foregroundStyle(Theme.gold).frame(minHeight: 44)
                }
            }
            .padding(16).glass(22)
        }
        HStack(spacing: 16) {
            QRCode(text: TeamCode.link(team.code).absoluteString)
                .frame(width: 104, height: 104)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(hex: 0xF2EEE6)))
                .accessibilityLabel("QR code for team \(team.code)")
            VStack(alignment: .leading, spacing: 6) {
                Text("Team code").capsLabel(Theme.textDim)
                Text(team.code).font(.brand(28, .semibold)).tracking(3).foregroundStyle(Theme.text)
                    .minimumScaleFactor(0.7).lineLimit(1)
                Text("Teammates type it in Mixology or scan it with the iPhone camera. No account needed.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).glass(22)

        VStack(spacing: 0) {
            ShareLink(item: "Join \(team.name) on Mixology. Code \(team.code) \(TeamCode.link(team.code).absoluteString)") {
                row("Share code", "Send it in Messages or anywhere", symbol: "chevron.right")
            }
            divider
            Toggle(isOn: $alertsOn) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Recipe alerts").font(.system(size: 17)).foregroundStyle(Theme.text)
                    Text("Alerts when a spec changes, showing exactly what changed. Checked when you open the app and in the background.")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.gold)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .onChange(of: alertsOn) { _, on in if on { Task { await TeamStore.requestAlertPermission() } } }
            if store.isLead {
                divider
                Button { pickingDrink = true } label: {
                    row("Change a recipe", "Edit a spec and send it to the team", symbol: "chevron.right")
                }
                .buttonStyle(.plain)
            }
        }
        .glass(22)

        HStack {
            Text("What changed").capsLabel(Theme.gold)
            Spacer()
            if !store.unseen.isEmpty { Text("\(store.unseen.count) new").capsLabel(Theme.gold) }
        }
        .padding(.horizontal, 4)
        if store.changes.isEmpty {
            Text("No changes yet. When a lead changes a spec, it shows here.")
                .font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(22)
        } else {
            VStack(spacing: 0) {
                ForEach(store.changes.prefix(20)) { c in
                    NavigationLink(value: c.id) { ChangeRow(change: c, teamSize: store.members.count) }
                        .buttonStyle(.plain)
                    if c.id != store.changes.prefix(20).last?.id { divider }
                }
            }
            .glass(22)
        }

        HStack {
            Text("Team · \(store.members.count)").capsLabel(Theme.gold)
            Spacer()
            Text("You're \(store.isLead ? "a lead" : "a member")").font(.system(size: 12)).foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, 4)
        VStack(spacing: 0) {
            ForEach(store.members) { m in
                HStack(spacing: 12) {
                    Avatar(name: m.name, image: m.photo, size: 44, ring: m.is_me == true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.name + (m.role == "lead" ? " · Lead" : "") + (m.is_me == true ? " (you)" : ""))
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                        Text(status(m)).font(.system(size: 12)).foregroundStyle(m.seen_latest == false ? Theme.pink : Theme.textDim)
                        if store.isLead, let p = m.progress, let n = m.memorised, let t = m.deck_total {
                            HStack(spacing: 8) {
                                StudyBar(value: p).frame(width: 90)
                                Text("\(n)/\(t) memorised").font(.system(size: 12)).foregroundStyle(Theme.textDim)
                            }
                            .padding(.top, 2)
                        }
                    }
                    Spacer()
                    if store.isLead, m.is_me != true, m.seen_latest == false, store.myLatest != nil,
                       store.changes.first?.id == store.myLatest?.id, let key = m.key {
                        Button("Remind") { Task { await store.remind(keys: [key]) } }
                            .font(.caps(11)).tracking(1.6).textCase(.uppercase).foregroundStyle(Theme.gold)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .accessibilityLabel("Remind \(m.name)")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .glass(22)

        Button("Leave team") { confirmLeave = true }
            .font(.system(size: 14)).foregroundStyle(Theme.textDim)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    private func status(_ m: TeamStore.Member) -> String {
        guard let latest = store.changes.first else { return "On the team" }
        return m.seen_latest == false ? "Hasn't seen the \(latest.drink_name) change" : "Seen the latest change"
    }

    private var divider: some View { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }

    private func row(_ title: String, _ sub: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17)).foregroundStyle(Theme.text)
                Text(sub).font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, caps: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).capsLabel(Theme.textDim, size: 10)
            TextField("", text: text, prompt: Text(prompt).foregroundColor(Theme.textFaint))
                .font(caps ? .brand(20, .medium) : .system(size: 17))
                .textInputAutocapitalization(caps ? .characters : .words)
                .autocorrectionDisabled(caps)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke))
        }
    }
}

/// One line in the feed: the drink, the first changes, who and when.
struct ChangeRow: View {
    let change: TeamChange
    var teamSize: Int

    var body: some View {
        HStack(spacing: 12) {
            if let d = HouseBook.drink(change.drink_id) { DrinkThumb(drink: d, size: 48) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if change.seen_by_me != true { Circle().fill(Theme.gold).frame(width: 7, height: 7) }
                    Text("\(change.drink_name) · v\(change.version)").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                }
                Text(change.summary).font(.system(size: 13)).foregroundStyle(Theme.textDim).lineLimit(2)
                Text("\(change.author_name) · \(change.date.formatted(.relative(presentation: .named))) · Seen \(change.seen_count ?? 0)/\(max(teamSize, 1))")
                    .font(.system(size: 11)).foregroundStyle(Theme.textFaint)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// What changed in one update: old struck through, new in gold, plus the lead's note.
struct ChangeDetailView: View {
    let change: TeamChange
    @State private var store = TeamStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var study: StudyRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .bottomLeading) {
                    if let p = HouseBook.drink(change.drink_id)?.photo {
                        Image(p).resizable().scaledToFill().frame(height: 230).frame(maxWidth: .infinity).clipped()
                    }
                    LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spec updated · v\(change.version - 1) → v\(change.version)").capsLabel(Theme.gold)
                        Text(change.drink_name).font(.display(30)).foregroundStyle(Theme.text)
                    }
                    .padding(20)
                }
                .frame(height: 230)

                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Avatar(name: change.author_name, image: change.authorImage, size: 56, ring: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(change.mine == true ? "\(change.author_name) (you)" : change.author_name)
                                    .font(.display(20)).foregroundStyle(Theme.text)
                                Text("Lead · \(change.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        if !change.note.isEmpty {
                            Text("\u{201C}\(change.note)\u{201D}").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.textDim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ChangeList(changes: change.changes)
                    Text("Seen by \(change.seen_count ?? 0) of \(max(store.members.count, 1))")
                        .font(.system(size: 12)).foregroundStyle(Theme.textFaint)
                    if let d = store.drink(change.drink_id) {
                        PrimaryButton(title: "Drill the new spec", symbol: "brain.head.profile") {
                            study = StudyRequest(drinks: [d], mode: .full)
                        }
                    }
                    Button("Got it") { dismiss() }
                        .font(.system(size: 15)).foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .ignoresSafeArea(edges: .top)
        .background(LuxeBackground())
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            ScreenHeader(title: "What changed") {
                RoundIconButton(symbol: "chevron.left", label: "Back", onPhoto: true) { dismiss() }
            } trailing: { EmptyView() }
            .padding(.horizontal, 16).padding(.top, 4)
        }
        .onAppear { store.markSeen([change.id]) }
        .fullScreenCover(item: $study) { r in StudyView(drinks: r.drinks, mode: r.mode) }
    }
}

/// The itemised diff, shared by the change view and the lead's review: the old value struck
/// through and the new one in gold.
struct ChangeList: View {
    let changes: [SpecChange]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(changes.count) \(changes.count == 1 ? "change" : "changes")")
                .font(.caps(11)).tracking(2.6).textCase(.uppercase).foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(changes.enumerated()), id: \.offset) { n, c in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(kindLabel(c)).font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) { values(c) }
                            VStack(alignment: .leading, spacing: 4) { values(c) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(c.kind == .changed ? "\(c.label): was \(c.old), now \(c.new)" : c.short)
                    if n < changes.count - 1 { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.stroke))
        }
    }

    @ViewBuilder private func values(_ c: SpecChange) -> some View {
        if !c.old.isEmpty {
            Text(c.old).font(.system(size: 17)).strikethrough().foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !c.old.isEmpty && !c.new.isEmpty {
            Image(systemName: "arrow.right").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
        }
        if !c.new.isEmpty {
            Text(c.new).font(.system(size: 17)).foregroundStyle(Theme.gold)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func kindLabel(_ c: SpecChange) -> String {
        switch c.kind {
        case .changed: return c.label
        case .added: return c.label.hasPrefix("Step") || ["Glass", "Ice", "Garnish"].contains(c.label) ? "Added" : "Ingredient added"
        case .removed: return c.label.hasPrefix("Step") || ["Glass", "Ice", "Garnish"].contains(c.label) ? "Removed" : "Ingredient removed"
        }
    }
}

/// Pick which house drink to change.
struct DrinkPicker: View {
    var onPick: (HouseDrink) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(TeamStore.shared.drinks) { d in
                Button { onPick(d) } label: {
                    HStack(spacing: 12) {
                        DrinkThumb(drink: d, size: 44)
                        Text(d.name).foregroundStyle(Theme.text)
                    }
                }
                .listRowBackground(Theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .navigationTitle("Change a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// A QR code drawn crisp at any size.
struct QRCode: View {
    let text: String

    var body: some View {
        if let img = Self.image(text) {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
        } else {
            Color.clear
        }
    }

    static func image(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage,
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The alert shown at the top of the app when a change arrives while it's open.
struct TeamChangeBanner: View {
    let change: TeamChange
    var onOpen: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let d = HouseBook.drink(change.drink_id) { DrinkThumb(drink: d, size: 44) }
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Team · recipe change").capsLabel(Theme.gold, size: 10)
                        Spacer()
                        Text("now").font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                    }
                    Text("\(change.drink_name) changed").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(change.summary).font(.system(size: 13)).foregroundStyle(Color(hex: 0xCFCAC1)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textDim)
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x16130E, alpha: 0.97)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.gold.opacity(0.3)))
        .shadow(color: .black.opacity(0.7), radius: 20, y: 8)
        .padding(.horizontal, 12)
    }
}
