import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import VisionKit

/// One photo in a Bar Scan: snapped here, uploaded from the library, or a scanned inventory page.
struct ScanPhoto: Identifiable {
    let id = UUID()
    let jpeg: Data
    let thumb: UIImage?
    /// Uploaded or scanned: kept sharp enough to read a written list, and read on its own.
    var detailed = false
}

/// One of the three drinks a Bar Scan offers, with its house-style photo once it's rendered.
struct DrinkOption: Identifiable {
    var recipe: Recipe
    var photo: UIImage?
    var rendering = false
    var photoError: String?
    var id: String { recipe.id }
    var glass: GlassGuide.Pick { GlassGuide.recommend(recipe) }
}

/// Drives Bar Scan: rapid photos of what's on the bar, Hope reading them in batches as they come in,
/// then three original drinks, each with its house-style photo, to swipe through and save.
@MainActor
@Observable
final class BarScanModel {
    /// Drinks offered per round.
    static let optionCount = 3

    let camera = BurstCamera()
    var authorized = BurstCameraAccess.authorized
    var denied = false

    private(set) var photos: [ScanPhoto] = []
    private(set) var readCount = 0
    private(set) var reading = 0
    /// Uploaded photos or scanned pages still being prepared.
    private(set) var importing = 0
    var ingredients: [ScannedIngredient] = []
    private var removed: Set<String> = []
    var scanError: String?
    var flash = false
    var torch = false {
        didSet { camera.setTorch(torch) }
    }

    var mood = ""
    var writing = false
    var options: [DrinkOption] = []
    /// The option the carousel is showing.
    var selected: String?
    var drinkError: String?
    private var made: [String] = []
    /// Options the bartender saved to Recipes, by recipe id.
    private var rows: [String: SavedRecipe] = [:]
    private var lastShot = Date.distantPast
    private var configured = false

    var api = MixologyAPI()

    var unread: Int { photos.count - readCount - reading }
    var isReading: Bool { reading > 0 || unread > 0 || importing > 0 }
    var full: Bool { photos.count >= BarScan.maxPhotos }
    var room: Int { max(0, BarScan.maxPhotos - photos.count) }
    var canCreate: Bool { ingredients.count >= 2 && !isReading && !writing }

    init() {
        camera.onPhoto = { [weak self] jpeg in self?.add(jpeg) }
    }

    // MARK: Camera

    func appear() async {
        if !authorized {
            authorized = await BurstCameraAccess.request()
            denied = !authorized
        }
        guard authorized else { return }
        if !configured { camera.configure(); configured = true }
        camera.start()
        if torch { camera.setTorch(true) }
    }

    func disappear() {
        camera.setTorch(false)
        camera.stop()
    }

    func shoot() {
        guard authorized, !full else { return }
        scanError = nil
        camera.capture()
        flash = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
        Task { try? await Task.sleep(for: .milliseconds(90)); flash = false }
    }

    private func add(_ jpeg: Data, detailed: Bool = false) {
        guard !full else { return }
        let thumb = UIImage(data: jpeg)?.preparingThumbnail(of: CGSize(width: 120, height: 160))
        photos.append(ScanPhoto(jpeg: jpeg, thumb: thumb, detailed: detailed))
        lastShot = Date()
        pump()
        // Read a short or final batch once the shutter goes quiet.
        Task {
            try? await Task.sleep(for: .milliseconds(1300))
            if Date().timeIntervalSince(lastShot) >= 1.2 { pump(force: true) }
        }
    }

    // MARK: Uploads and scanned pages

    /// Photos picked from the library: the bar itself, or a picture of an inventory sheet.
    func upload(_ items: [PhotosPickerItem]) async {
        await bringIn(items.count) { i in try? await items[i].loadTransferable(type: Data.self) }
    }

    /// Pages from the document scanner.
    func addPages(_ scan: VNDocumentCameraScan) async {
        await bringIn(scan.pageCount) { i in scan.imageOfPage(at: i).jpegData(compressionQuality: 0.9) }
    }

    /// Prepares images one at a time (full-size photos are big) and queues each for Hope as soon as it's ready.
    private func bringIn(_ count: Int, _ load: @MainActor (Int) async -> Data?) async {
        guard count > 0 else { return }
        let take = min(count, room)
        scanError = take < count ? "One scan holds \(BarScan.maxPhotos) photos, so the last \(count - take) were left out." : nil
        importing += take
        var failed = 0
        for i in 0..<take {
            var jpeg: Data?
            if let raw = await load(i) {
                jpeg = await Task.detached(priority: .userInitiated) { BurstCamera.detailed(raw) }.value
            }
            importing -= 1
            if let jpeg { add(jpeg, detailed: true) } else { failed += 1 }
        }
        if failed > 0 { scanError = "\(failed) photo\(failed == 1 ? "" : "s") couldn't be opened. Try again." }
    }

    func clearPhotos() {
        guard reading == 0, importing == 0 else { return }
        photos.removeAll()
        readCount = 0
        scanError = nil
    }

    // MARK: Reading the photos

    /// Sends the next batch: a full one while shooting, or whatever is waiting once the shutter rests.
    func pump(force: Bool = false) {
        guard reading == 0, unread > 0 else { return }
        let start = readCount
        let size = BarScan.nextBatch(photos[start...].map(\.detailed), force: force)
        guard size > 0 else { return }
        let batch = Array(photos[start..<(start + size)])
        reading = batch.count
        Task {
            do {
                let found = try await api.scanIngredients(photos: batch.map(\.jpeg), known: ingredients.map(\.name))
                withAnimation(.easeOut(duration: 0.25)) {
                    ingredients = BarScan.merge(ingredients, found, removed: removed)
                }
                readCount = start + batch.count
            } catch {
                // Skip the batch rather than loop on it; the bartender can reshoot.
                readCount = start + batch.count
                scanError = error.localizedDescription
            }
            reading = 0
            pump(force: Date().timeIntervalSince(lastShot) >= 1.2)
        }
    }

    func remove(_ i: ScannedIngredient) {
        removed.insert(i.id)
        withAnimation(.easeOut(duration: 0.2)) { ingredients.removeAll { $0.id == i.id } }
    }

    func addTyped(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        removed.remove(BarScan.key(n))
        withAnimation(.easeOut(duration: 0.2)) {
            ingredients = BarScan.merge(ingredients, [ScannedIngredient(name: n, category: "other")])
        }
    }

    // MARK: The drinks

    func create(_ context: ModelContext) async {
        guard canCreate else { return }
        drinkError = nil
        withAnimation { writing = true }
        defer { withAnimation { writing = false } }
        do {
            let recipes = try await api.pantryRecipes(ingredients: BarScan.pantry(ingredients).map(\.name), request: mood, avoid: made,
                                                      count: Self.optionCount)
            made.append(contentsOf: recipes.map(\.name))
            // Photos of the last round's drinks that weren't saved aren't needed any more.
            for o in options where !isSaved(o.id) { DrinkPhotoStore.delete(o.recipe.photo) }
            withAnimation(.easeOut(duration: 0.3)) {
                options = recipes.map { DrinkOption(recipe: $0) }
                selected = options.first?.id
            }
            for r in recipes { Task { await render(r.id, context) } }
        } catch {
            drinkError = error.localizedDescription
        }
    }

    /// Photographs one option in the house style, filled to its glass, and keeps the shot with it (and its saved copy).
    func render(_ id: String, _ context: ModelContext) async {
        guard let i = options.firstIndex(where: { $0.id == id }) else { return }
        options[i].rendering = true
        options[i].photoError = nil
        let recipe = options[i].recipe
        let refs = BarScan.references(forGlass: recipe.glass).compactMap(BurstCamera.reference)
        do {
            let (jpeg, url) = try await api.drinkImage(for: recipe, references: refs)
            let file = DrinkPhotoStore.save(jpeg, for: id)
            guard let j = options.firstIndex(where: { $0.id == id }) else {
                DrinkPhotoStore.delete(file) // a newer round replaced it
                return
            }
            options[j].recipe.photo = file
            options[j].recipe.photoURL = url
            options[j].rendering = false
            withAnimation(.easeOut(duration: 0.5)) { options[j].photo = UIImage(data: jpeg) }
            if let row = liveRow(id) {
                row.data = (try? JSONEncoder().encode(options[j].recipe)) ?? row.data
                try? context.save()
            }
        } catch {
            guard let j = options.firstIndex(where: { $0.id == id }) else { return }
            options[j].rendering = false
            options[j].photoError = error.localizedDescription
        }
    }

    private func liveRow(_ id: String) -> SavedRecipe? {
        guard let r = rows[id], r.modelContext != nil, !r.isDeleted else { return nil }
        return r
    }

    func isSaved(_ id: String) -> Bool { liveRow(id) != nil }

    /// Saves the option to Recipes (under Bar Scan creations), or takes it back out.
    func toggleSave(_ id: String, _ context: ModelContext) {
        if let row = liveRow(id) {
            context.delete(row)
            rows[id] = nil
        } else if let o = options.first(where: { $0.id == id }) {
            let row = SavedRecipe(o.recipe)
            context.insert(row)
            rows[id] = row
        }
        try? context.save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

enum BurstCameraAccess {
    static var authorized: Bool { CameraPoseService.authorized }
    static func request() async -> Bool { await CameraPoseService.requestAccess() }
}

struct BarScanView: View {
    @Bindable var model: BarScanModel
    var onOpen: (Recipe) -> Void
    @Environment(\.modelContext) private var context
    @State private var typed = ""
    @State private var burst: Task<Void, Never>?
    @State private var picked: [PhotosPickerItem] = []
    @State private var scanningPages = false
    @FocusState private var typing: Bool
    private let moods = ["Surprise me", "Bright & sour", "Spirit-forward", "Low-ABV", "Tropical", "Dessert"]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sources
            camera
            if !model.photos.isEmpty { strip }
            status
            shelf
            moodPicker
            createButton
            if !model.options.isEmpty || model.writing { carousel.id(BarScanView.optionsAnchor) }
        }
        .task { await model.appear() }
        .onDisappear { stopBurst(); model.disappear() }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task { await model.upload(items) }
        }
        .fullScreenCover(isPresented: $scanningPages, onDismiss: { Task { await model.appear() } }) {
            DocumentScanner { result in
                scanningPages = false
                switch result {
                case .success(let scan?): Task { await model.addPages(scan) }
                case .success(nil): break
                case .failure(let e): model.scanError = e.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: Upload or scan an inventory

    /// Other ways in besides the camera below: library photos, or the document scanner for a written stock list.
    private var sources: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $picked, maxSelectionCount: min(20, max(1, model.room)), matching: .images) {
                sourceLabel("photo.on.rectangle", "Upload photos")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Upload photos")
            .accessibilityHint("Pick pictures of your bar or your inventory list")
            if VNDocumentCameraViewController.isSupported {
                Button {
                    stopBurst()
                    model.disappear() // the scanner needs the camera
                    scanningPages = true
                } label: {
                    sourceLabel("doc.viewfinder", "Scan list")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scan inventory list")
                .accessibilityHint("Scans a printed or handwritten inventory")
            }
        }
        .disabled(model.full)
        .opacity(model.full ? 0.45 : 1)
    }

    private func sourceLabel(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.gold)
            Text(title).font(.system(size: 15)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Capsule().fill(Theme.panel))
        .overlay(Capsule().stroke(Theme.stroke))
        .contentShape(Capsule())
    }

    // MARK: Camera

    private var camera: some View {
        ZStack {
            if model.authorized {
                CameraPreview(session: model.camera.session)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera").font(.system(size: 34, weight: .ultraLight)).foregroundStyle(Theme.gold)
                    Text(model.denied ? "Camera access is off for Mixology." : "Bar Scan needs the camera.")
                        .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                    if model.denied {
                        Button("Open Settings") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }
                        .font(.caps(12)).tracking(2).foregroundStyle(Theme.gold).frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.panel)
            }
            Color.white.opacity(model.flash ? 0.35 : 0).allowsHitTesting(false)
            VStack {
                HStack {
                    Text(model.full ? "\(model.photos.count) · full" : "\(model.photos.count) photos")
                        .capsLabel(Theme.text, size: 10)
                        .padding(.horizontal, 10).frame(minHeight: 30)
                        .background(Capsule().fill(Theme.hud))
                        .accessibilityLabel("\(model.photos.count) photos taken")
                    Spacer()
                    Button { model.torch.toggle() } label: {
                        Image(systemName: model.torch ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(model.torch ? Theme.gold : Theme.text)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Theme.hud))
                    }
                    .accessibilityLabel(model.torch ? "Turn light off" : "Turn light on")
                }
                Spacer()
                shutter
                Text("Tap to snap · hold for rapid fire").capsLabel(Theme.text.opacity(0.8), size: 9)
                    .padding(.top, 6)
            }
            .padding(14)
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius + 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius + 6, style: .continuous).stroke(Theme.stroke))
    }

    private var shutter: some View {
        ZStack {
            Circle().stroke(Theme.gold.opacity(0.8), lineWidth: 2).frame(width: 78, height: 78)
            Circle().fill(burst != nil ? Theme.gold : Theme.text).frame(width: burst != nil ? 58 : 64, height: burst != nil ? 58 : 64)
        }
        .animation(.easeOut(duration: 0.12), value: burst != nil)
        .opacity(model.authorized && !model.full ? 1 : 0.4)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in startBurst() }
                .onEnded { _ in stopBurst() }
        )
        .accessibilityElement()
        .accessibilityLabel("Shutter")
        .accessibilityHint("Takes a photo. Hold for rapid photos.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.shoot() }
    }

    /// First shot on touch, then about four a second while the shutter is held.
    private func startBurst() {
        guard burst == nil else { return }
        model.shoot()
        burst = Task {
            try? await Task.sleep(for: .milliseconds(350))
            while !Task.isCancelled && !model.full {
                model.shoot()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func stopBurst() {
        burst?.cancel()
        burst = nil
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Shots").capsLabel(Theme.textDim, size: 10)
                Spacer()
                Button("Clear") { model.clearPhotos() }
                    .font(.caps(10)).tracking(2).foregroundStyle(Theme.textDim)
                    .frame(minHeight: 44)
                    .disabled(model.reading > 0 || model.importing > 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(Array(model.photos.enumerated().reversed()), id: \.element.id) { i, p in
                        ZStack(alignment: .bottomTrailing) {
                            Group {
                                if let t = p.thumb { Image(uiImage: t).resizable().scaledToFill() } else { Theme.panel }
                            }
                            .frame(width: 48, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            if i < model.readCount {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 12))
                                    .foregroundStyle(Theme.gold).padding(3)
                            }
                        }
                    }
                }
            }
            .frame(height: 64)
            .accessibilityHidden(true)
        }
    }

    private var waiting: Int { model.reading + model.unread + model.importing }

    @ViewBuilder private var status: some View {
        if model.isReading {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.gold)
                Text("Hope is reading \(waiting) photo\(waiting == 1 ? "" : "s")…")
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
            }
        } else if let e = model.scanError {
            Text(e).font(.system(size: 14)).foregroundStyle(Theme.pink)
        } else if model.photos.isEmpty {
            Text("Snap your back bar, fridge and shelves, upload photos you already have, or scan a printed or handwritten inventory. Hope keeps a list of what you have.")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: What's on hand

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "On hand", trailing: model.ingredients.isEmpty ? "" : "\(model.ingredients.count)")
            if !model.ingredients.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(model.ingredients) { i in
                        Button { model.remove(i) } label: {
                            HStack(spacing: 6) {
                                Text(i.name).font(.system(size: 14)).foregroundStyle(Theme.text)
                                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.textFaint)
                            }
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(Capsule().fill(Theme.panel))
                            .overlay(Capsule().stroke(Theme.stroke))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i.name)
                        .accessibilityHint("Removes it from the list")
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.gold)
                TextField("Add something Hope missed", text: $typed)
                    .font(.system(size: 15)).foregroundStyle(Theme.text)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit { model.addTyped(typed); typed = "" }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panel))
        }
    }

    private var moodPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mood (optional)").capsLabel(Theme.textDim, size: 10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(moods, id: \.self) { m in
                        let on = model.mood == m
                        Button { model.mood = on ? "" : m } label: {
                            Text(m).font(.system(size: 14)).foregroundStyle(on ? Color.black : Theme.text)
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .background(Capsule().fill(on ? Theme.gold : Theme.chip))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    @ViewBuilder private var createButton: some View {
        PrimaryButton(title: model.options.isEmpty ? "Create 3 drinks" : "3 more drinks", symbol: "sparkles") {
            typing = false
            Task { await model.create(context) }
        }
        .disabled(!model.canCreate)
        .opacity(model.canCreate ? 1 : 0.45)
        if model.ingredients.count < 2 && !model.isReading {
            Text("Hope needs at least two ingredients.").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
        }
        if let e = model.drinkError {
            Text(e).font(.system(size: 14)).foregroundStyle(Theme.pink)
        }
    }

    // MARK: The three drinks

    static let optionsAnchor = "barscan-options"
    /// Space each side of the centred card; neighbours show `cardInset - cardGap` points.
    static let cardInset: CGFloat = 30
    static let cardGap: CGFloat = 12

    private var carousel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: model.writing ? "Inventing" : "Your drinks",
                          trailing: model.writing ? "" : "\(position) of \(model.options.count) · swipe")
            if model.writing {
                placeholder
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Self.cardGap) {
                        ForEach(model.options) { o in
                            optionCard(o)
                                // Full width of the scroll view minus its side margins, so the snapped card sits dead centre.
                                .containerRelativeFrame(.horizontal)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Self.cardInset, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $model.selected)
                // Run the carousel to the screen edges (the page has 16 pt padding) so neighbours peek in on both sides.
                .padding(.horizontal, -16)
                dots
            }
        }
    }

    private var position: Int { (model.options.firstIndex { $0.id == model.selected } ?? 0) + 1 }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(model.options) { o in
                Capsule().fill(o.id == model.selected ? Theme.gold : Theme.chip)
                    .frame(width: o.id == model.selected ? 18 : 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.2), value: model.selected)
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        VStack(spacing: 12) {
            ProgressView().tint(Theme.gold)
            Text("Hope is inventing three drinks…").capsLabel(Theme.textDim, size: 10)
        }
        .frame(maxWidth: .infinity).aspectRatio(1.2, contentMode: .fit)
        .glass(Theme.radius + 6)
    }

    private func optionCard(_ o: DrinkOption) -> some View {
        let d = o.recipe
        let pick = o.glass
        let saved = model.isSaved(o.id)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                // A square the full width of the card, with the photo filling it edge to edge.
                Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                    if let img = o.photo {
                        Image(uiImage: img).resizable().scaledToFill().transition(.opacity)
                    } else {
                        ZStack {
                            LinearGradient(colors: [Theme.panelRaised, Theme.bg], startPoint: .top, endPoint: .bottom)
                            VStack(spacing: 12) {
                                if o.rendering { ProgressView().tint(Theme.gold) }
                                else { Image(systemName: "wineglass").font(.system(size: 40, weight: .ultraLight)).foregroundStyle(Theme.gold) }
                                Text(o.rendering ? "Styling the shot…" : "No photo yet").capsLabel(Theme.textDim, size: 10)
                            }
                        }
                    }
                }
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.5), Theme.panel], startPoint: .center, endPoint: .bottom)
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bar Scan original").capsLabel(Theme.gold, size: 10)
                    Text(d.name).font(.display(32)).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.7)
                }
                .padding(18)
            }
            VStack(alignment: .leading, spacing: 12) {
                if let b = d.blurb {
                    Text(b).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GlassRecommendation(pick: pick)
                Text([d.style, "\(Oz.label(d.totalOz)) poured"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                if let e = o.photoError {
                    HStack {
                        Text(e).font(.system(size: 13)).foregroundStyle(Theme.pink)
                        Spacer()
                        Button("Retry photo") { Task { await model.render(o.id, context) } }
                            .font(.caps(10)).tracking(2).foregroundStyle(Theme.gold).frame(minHeight: 44)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Button { model.toggleSave(o.id, context) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.system(size: 14, weight: .light))
                            Text(saved ? "Saved" : "Save").font(.caps(12)).tracking(2).textCase(.uppercase)
                        }
                        .foregroundStyle(saved ? Color.black : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Capsule().fill(saved ? Theme.gold : Theme.panelRaised))
                        .overlay(Capsule().stroke(Theme.gold.opacity(saved ? 0 : 0.34)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(saved ? "Saved to Recipes" : "Save to Recipes")
                    .accessibilityHint(saved ? "Removes it from Bar Scan creations" : "Adds it to Bar Scan creations in Recipes")
                    Button { onOpen(o.recipe) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "wineglass").font(.system(size: 14, weight: .light))
                            Text("Recipe").font(.caps(12)).tracking(2).textCase(.uppercase)
                        }
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Capsule().fill(Theme.panelRaised))
                        .overlay(Capsule().stroke(Theme.stroke))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .glass(Theme.radius + 6)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius + 6, style: .continuous))
    }
}

/// The recommended glass, drawn filled to where the drink will sit, with its size and how full it gets.
struct GlassRecommendation: View {
    let pick: GlassGuide.Pick
    var body: some View {
        HStack(spacing: 12) {
            GlassFillGauge(glass: pick.glass, fill: pick.fill, iced: pick.ice != .none)
                .frame(width: 34, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text("Recommended glass").capsLabel(Theme.textFaint, size: 9)
                Text(pick.label).font(.system(size: 14)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("About \(Oz.label(pick.liquidOz)) in the glass after dilution")
                    .font(.system(size: 12)).foregroundStyle(Theme.textDim)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panelRaised))
        .accessibilityElement(children: .combine)
    }
}

/// A small line drawing of the glass with its liquid level.
struct GlassFillGauge: View {
    let glass: GlassGuide.Glass
    let fill: Double
    var iced = false

    private enum Kind { case coupe, martini, flute, nick, rocks, tall, wine, mug }
    private var kind: Kind {
        switch glass.name {
        case "Coupe": return .coupe
        case "Martini": return .martini
        case "Flute": return .flute
        case "Nick & Nora": return .nick
        case "Highball", "Collins": return .tall
        case "Wine glass": return .wine
        case "Copper mug": return .mug
        default: return .rocks
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let (bowl, stem) = shape(in: CGRect(origin: .zero, size: size))
            let level = min(max(fill, 0), 1)
            let b = bowl.boundingRect
            let liquid = CGRect(x: b.minX, y: b.maxY - b.height * level, width: b.width, height: b.height * level)
            ctx.drawLayer { layer in
                layer.clip(to: bowl)
                layer.fill(Path(liquid), with: .color(Theme.gold.opacity(0.75)))
                if iced {
                    let cube = min(b.width, b.height) * 0.32
                    for (dx, dy) in [(0.18, 0.62), (0.5, 0.42), (0.3, 0.2)] {
                        let r = CGRect(x: b.minX + b.width * dx, y: b.minY + b.height * dy, width: cube, height: cube)
                        layer.stroke(Path(roundedRect: r, cornerRadius: 2), with: .color(.white.opacity(0.55)), lineWidth: 0.8)
                    }
                }
            }
            ctx.stroke(bowl, with: .color(Theme.text.opacity(0.8)), lineWidth: 1)
            ctx.stroke(stem, with: .color(Theme.text.opacity(0.8)), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    /// The bowl (what holds liquid) and the stem/foot lines, in `r`.
    private func shape(in r: CGRect) -> (Path, Path) {
        var bowl = Path(), stem = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        func stemmed(_ bowlBottom: CGFloat) {
            stem.move(to: CGPoint(x: x + w / 2, y: bowlBottom)); stem.addLine(to: CGPoint(x: x + w / 2, y: y + h))
            stem.move(to: CGPoint(x: x + w * 0.22, y: y + h)); stem.addLine(to: CGPoint(x: x + w * 0.78, y: y + h))
        }
        switch kind {
        case .coupe:
            bowl.move(to: CGPoint(x: x, y: y + h * 0.15))
            bowl.addQuadCurve(to: CGPoint(x: x + w, y: y + h * 0.15), control: CGPoint(x: x + w / 2, y: y + h * 0.85))
            bowl.closeSubpath(); stemmed(y + h * 0.5)
        case .martini:
            bowl.move(to: CGPoint(x: x, y: y + h * 0.1)); bowl.addLine(to: CGPoint(x: x + w, y: y + h * 0.1))
            bowl.addLine(to: CGPoint(x: x + w / 2, y: y + h * 0.55)); bowl.closeSubpath(); stemmed(y + h * 0.55)
        case .nick:
            bowl.move(to: CGPoint(x: x + w * 0.15, y: y + h * 0.08))
            bowl.addLine(to: CGPoint(x: x + w * 0.85, y: y + h * 0.08))
            bowl.addQuadCurve(to: CGPoint(x: x + w * 0.15, y: y + h * 0.08), control: CGPoint(x: x + w / 2, y: y + h * 0.9))
            bowl.closeSubpath(); stemmed(y + h * 0.5)
        case .flute:
            bowl.addRoundedRect(in: CGRect(x: x + w * 0.32, y: y, width: w * 0.36, height: h * 0.68),
                                cornerSize: CGSize(width: w * 0.16, height: w * 0.16))
            stemmed(y + h * 0.68)
        case .wine:
            bowl.addEllipse(in: CGRect(x: x + w * 0.1, y: y - h * 0.1, width: w * 0.8, height: h * 0.7))
            bowl = bowl.intersection(Path(CGRect(x: x, y: y + h * 0.05, width: w, height: h)))
            stemmed(y + h * 0.6)
        case .tall:
            bowl.addRoundedRect(in: CGRect(x: x + w * 0.24, y: y, width: w * 0.52, height: h), cornerSize: CGSize(width: 3, height: 3))
        case .mug:
            bowl.addRoundedRect(in: CGRect(x: x + w * 0.1, y: y + h * 0.15, width: w * 0.65, height: h * 0.85), cornerSize: CGSize(width: 4, height: 4))
            stem.addRoundedRect(in: CGRect(x: x + w * 0.72, y: y + h * 0.35, width: w * 0.24, height: h * 0.4), cornerSize: CGSize(width: 5, height: 5))
        case .rocks:
            bowl.addRoundedRect(in: CGRect(x: x + w * 0.08, y: y + h * 0.3, width: w * 0.84, height: h * 0.7), cornerSize: CGSize(width: 3, height: 3))
        }
        return (bowl, stem)
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let h = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let w = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? s.width : s.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].items.isEmpty ? 0 : spacing
            rows[rows.count - 1].items.append(i)
            rows[rows.count - 1].width += s.width + gap
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, s.height)
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
