import SwiftUI

/// Practice: pick up where you left off, then one clear choice of how to practise.
struct PracticeHubView: View {
    @State private var school = ShakeSchoolStore.shared
    @Environment(\.openTab) private var openTab
    @State private var recipes: RecipesSheet?

    enum RecipesSheet: String, Identifiable { case saved, scan, ask; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hope coaches on camera").capsLabel(Theme.gold)
                        Text("Practice").font(.display(30)).foregroundStyle(Theme.text)
                            .accessibilityAddTraits(.isHeader)
                    }
                    NavigationLink { ShakeSchoolView() } label: { continueCard }
                        .buttonStyle(.plain)
                    Text("Pick how to practise").capsLabel(Theme.textDim).padding(.top, 4)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        Button { openTab(.book) } label: {
                            tile("book.closed", "House drinks", "Build them on camera with Hope")
                        }
                        NavigationLink { TechniqueDrillsView() } label: {
                            tile("drop", "Technique drills", "Pour, shake and stir, scored")
                        }
                        Button { recipes = .scan } label: {
                            tile("viewfinder", "Bar Scan", "Invent drinks from your bar")
                        }
                        Button { recipes = .ask } label: {
                            tile("waveform", "Ask Hope", "Any classic, or an idea")
                        }
                    }
                    .buttonStyle(.plain)
                    Button { recipes = .saved } label: {
                        HStack {
                            Text("Saved recipes & classics").font(.system(size: 16)).foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                        }
                        .padding(.horizontal, 18).frame(minHeight: 56)
                        .glass(18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(LuxeBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $recipes) { r in
                switch r {
                case .saved: RecipesView()
                case .scan: RecipesView(startPage: .scan)
                case .ask: RecipesView(ask: true)
                }
            }
        }
    }

    private var continueCard: some View {
        let p = school.progress
        let lesson = p.current
        let total = ShakeCurriculum.all.count
        return ZStack(alignment: .bottomLeading) {
            if let photo = HouseBook.drinks.first(where: { $0.photo != nil })?.photo {
                Image(photo).resizable().scaledToFill()
                    .frame(height: 190).frame(maxWidth: .infinity).clipped()
                    .accessibilityHidden(true)
            }
            LinearGradient(colors: [.clear, Color.black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(lesson == nil ? "Shake School · done" : "Continue · Shake School").capsLabel(Theme.gold, size: 10)
                Text(lesson?.title ?? "Go for three stars").font(.display(24)).foregroundStyle(Theme.text)
                HStack(spacing: 10) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.2))
                            Capsule().fill(Theme.gold).frame(width: g.size.width * Double(p.finishedCount) / Double(max(1, total)))
                        }
                    }
                    .frame(height: 4)
                    Text("\(p.finishedCount) of \(total)").font(.system(size: 13)).foregroundStyle(Theme.text)
                }
            }
            .padding(18)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.gold.opacity(0.3)))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Shake School")
    }

    private func tile(_ symbol: String, _ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .light)).foregroundStyle(Theme.gold)
                .frame(height: 26)
            Text(title).font(.system(size: 16)).foregroundStyle(Theme.text)
            Text(sub).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .glass(20)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
