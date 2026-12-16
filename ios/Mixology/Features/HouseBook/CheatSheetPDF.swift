import SwiftUI
import UIKit
import PDFKit

/// Builds the printable cheat sheet: US Letter pages, three drink cards across, the flight as a table,
/// then an optional prep page. Drawn with SwiftUI into a PDF so the text stays sharp when printed.
@MainActor
enum CheatSheetPDF {
    static let page = CGSize(width: 612, height: 792)
    static let margin: CGFloat = 30
    static let gap: CGFloat = 12
    static var contentWidth: CGFloat { page.width - margin * 2 }
    static var column: CGFloat { (contentWidth - gap * 2) / 3 }

    enum Block {
        case row([HouseDrink])
        case quickCheck([HouseDrink], with: [HouseDrink])
        case flight([HouseDrink])
        case prepPair([HouseComponent])
    }

    /// Writes the sheet for these drinks to a temporary file and returns its URL.
    static func make(drinks: [HouseDrink], title: String = HouseBook.title, date: Date = .now) throws -> URL {
        let singles = drinks.filter { $0.flight == nil }
        let flight = drinks.filter { $0.flight != nil }

        // Cards three across; the quick check fills the last row's spare slot when there is one.
        var blocks: [Block] = []
        var rows = stride(from: 0, to: singles.count, by: 3).map { Array(singles[$0..<min($0 + 3, singles.count)]) }
        if let last = rows.last, last.count < 3 {
            rows.removeLast()
            blocks += rows.map(Block.row)
            blocks.append(.quickCheck(drinks, with: last))
        } else {
            blocks += rows.map(Block.row)
            blocks.append(.quickCheck(drinks, with: []))
        }
        if !flight.isEmpty { blocks.append(.flight(flight)) }

        let prep = CheatSheet.prep(drinks)
        let prepBlocks = stride(from: 0, to: prep.count, by: 2).map { Block.prepPair(Array(prep[$0..<min($0 + 2, prep.count)])) }

        let stamp = date.formatted(.dateTime.month(.wide).year())
        var pages = paginate(blocks, label: "CHEAT SHEET")
        let prepPages = paginate(prepBlocks, label: "PREP · OPTIONAL")
        pages += prepPages

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(title) Cheat Sheet.pdf".replacingOccurrences(of: "/", with: "-"))
        try? FileManager.default.removeItem(at: url)
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        for (n, p) in pages.enumerated() {
            let view = PageView(title: title, label: p.label, number: n + 1, total: pages.count, stamp: stamp,
                                blocks: p.blocks)
            let r = ImageRenderer(content: view)
            r.proposedSize = ProposedViewSize(page)
            r.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return url
    }

    private struct Page { var label: String; var blocks: [Block] }

    /// Packs blocks onto pages by their measured height.
    private static func paginate(_ blocks: [Block], label: String) -> [Page] {
        let usable = page.height - margin * 2 - 34 - 18   // header and footer
        var pages: [Page] = []
        var current: [Block] = []
        var used: CGFloat = 0
        for b in blocks {
            let h = height(of: b) + gap
            if used + h > usable, !current.isEmpty {
                pages.append(Page(label: label, blocks: current))
                current = []
                used = 0
            }
            current.append(b)
            used += h
        }
        if !current.isEmpty { pages.append(Page(label: label, blocks: current)) }
        return pages
    }

    private static func height(of b: Block) -> CGFloat {
        let r = ImageRenderer(content: BlockView(block: b).frame(width: contentWidth).fixedSize(horizontal: false, vertical: true))
        r.proposedSize = ProposedViewSize(width: contentWidth, height: nil)
        var h: CGFloat = 0
        r.render { size, _ in h = size.height }
        return h
    }
}

// MARK: - Print styling

private enum Ink {
    static let text = Color(red: 0.08, green: 0.07, blue: 0.06)
    static let accent = Color(red: 0.48, green: 0.33, blue: 0.13)
    static let band = Color(red: 0.945, green: 0.925, blue: 0.89)
    static let faint = Color(red: 0.45, green: 0.43, blue: 0.40)
    static let rule = Color(red: 0.85, green: 0.82, blue: 0.77)

    static func caps(_ size: CGFloat) -> Font { .brand(size, .semibold) }
    static func body(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: size, weight: w) }
}

private struct PageView: View {
    var title: String
    var label: String
    var number: Int
    var total: Int
    var stamp: String
    var blocks: [CheatSheetPDF.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: CheatSheetPDF.gap) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).font(.brand(10, .semibold)).tracking(3)
                Spacer()
                Text("\(label) · \(number)/\(total)").font(Ink.caps(7)).tracking(1.4).foregroundStyle(Ink.accent)
            }
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(Ink.text).frame(height: 1.5) }
            .frame(height: 34, alignment: .bottom)

            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in BlockView(block: b) }

            Spacer(minLength: 0)
            HStack {
                Text("Specs as your team has them in Mixology · \(stamp)")
                Spacer()
                if number < total { Text("Over →") }
            }
            .font(Ink.body(6.5)).foregroundStyle(Ink.faint)
            .frame(height: 18, alignment: .bottom)
        }
        .foregroundStyle(Ink.text)
        .padding(CheatSheetPDF.margin)
        .frame(width: CheatSheetPDF.page.width, height: CheatSheetPDF.page.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }
}

private struct BlockView: View {
    var block: CheatSheetPDF.Block

    var body: some View {
        switch block {
        case let .row(drinks):
            HStack(alignment: .top, spacing: CheatSheetPDF.gap) {
                ForEach(drinks) { d in DrinkCard(drink: d).frame(width: CheatSheetPDF.column) }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .quickCheck(all, extra):
            HStack(alignment: .top, spacing: CheatSheetPDF.gap) {
                ForEach(extra) { d in DrinkCard(drink: d).frame(width: CheatSheetPDF.column) }
                QuickCheck(drinks: all)
                    .frame(width: extra.isEmpty ? CheatSheetPDF.contentWidth
                                                : CheatSheetPDF.contentWidth - CGFloat(extra.count) * (CheatSheetPDF.column + CheatSheetPDF.gap))
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .flight(drinks):
            FlightTable(drinks: drinks)
        case let .prepPair(items):
            HStack(alignment: .top, spacing: 20) {
                ForEach(items) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(Ink.body(11, .heavy))
                        Text(c.lines.joined(separator: " ")).font(Ink.body(9.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: (CheatSheetPDF.contentWidth - 20) / 2, alignment: .leading)
                }
            }
        }
    }
}

private struct DrinkCard: View {
    var drink: HouseDrink

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(drink.name).font(Ink.body(12, .heavy)).fixedSize(horizontal: false, vertical: true)
            Text(CheatSheet.method(drink)).font(Ink.caps(5.8)).tracking(0.9).foregroundStyle(Ink.accent)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(drink.ingredients.enumerated()), id: \.offset) { _, i in
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(CheatSheet.pretty(i.amount)).font(Ink.body(8.3, .bold)).foregroundStyle(Ink.accent)
                            .frame(width: 50, alignment: .leading)
                        (Text(i.item).font(Ink.body(8.3, .bold)) + Text(tag(i)).font(Ink.caps(5)).foregroundColor(Ink.faint))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 1)
            (Text(buildLine) + Text(garnishLabel).bold() + Text(garnishText))
                .font(Ink.body(8.1)).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("CUE").font(Ink.caps(5.8)).foregroundStyle(Ink.accent)
                Text(CheatSheet.cue(for: drink)).font(Ink.body(8, .bold)).italic()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.band)
            if !drink.bookNote.isEmpty {
                Text("Note: " + drink.bookNote).font(Ink.body(6.8, .bold)).foregroundStyle(Ink.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
        .overlay(alignment: .top) { Rectangle().fill(Ink.text).frame(height: 1) }
    }

    private func tag(_ i: HouseIngredient) -> String {
        var t: [String] = []
        if i.batched { t.append("BATCH") }
        switch i.stage {
        case .glassFirst: t.append("GLASS FIRST")
        case .top: t.append("TOP")
        case .tin: break
        }
        return t.isEmpty ? "" : "  " + t.joined(separator: " · ")
    }

    private var buildLine: String {
        let steps = drink.steps.filter { !$0.lowercased().hasPrefix("garnish") }
        let s = steps.joined(separator: ". ")
        return s.isEmpty ? "" : s + ". "
    }

    private var hasGarnish: Bool { !drink.garnish.isEmpty && drink.garnish != "N/A" }
    private var garnishLabel: String { hasGarnish ? "Garnish: " : "" }
    private var garnishText: String { hasGarnish ? drink.garnish + "." : "" }
}

private struct QuickCheck: View {
    var drinks: [HouseDrink]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Quick check").font(Ink.body(12, .heavy))
            Text("ICE & GLASS AT A GLANCE").font(Ink.caps(5.8)).tracking(0.9).foregroundStyle(Ink.accent)
            ForEach(Array(CheatSheet.quickCheck(drinks).enumerated()), id: \.offset) { _, g in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(g.0).font(Ink.body(8.3, .bold)).foregroundStyle(Ink.accent).frame(width: 50, alignment: .leading)
                    Text(g.1.joined(separator: " · ")).font(Ink.body(8.3, .bold)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(Ink.text).frame(height: 1) }
    }
}

private struct FlightTable: View {
    var drinks: [HouseDrink]

    var body: some View {
        let rows = CheatSheet.flightTable(drinks)
        let first: CGFloat = 110
        let cell = (CheatSheetPDF.contentWidth - first) / CGFloat(max(drinks.count, 1))
        VStack(alignment: .leading, spacing: 3) {
            Text(drinks.first?.flight ?? "Flight").font(Ink.body(12, .heavy))
            Text(CheatSheet.method(drinks[0])).font(Ink.caps(5.8)).tracking(0.9).foregroundStyle(Ink.accent)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("Tin").frame(width: first, alignment: .leading).padding(.leading, 4)
                    ForEach(drinks) { d in
                        Text(CheatSheet.flightColumn(d.name, in: drinks)).frame(width: cell)
                    }
                }
                .font(Ink.body(8.5, .bold)).foregroundStyle(.white)
                .padding(.vertical, 4).background(Ink.text)
                ForEach(Array(rows.enumerated()), id: \.offset) { n, r in
                    HStack(spacing: 0) {
                        Text(r.item).font(Ink.body(8.3, .bold)).foregroundStyle(Ink.accent)
                            .frame(width: first, alignment: .leading).padding(.leading, 4)
                        ForEach(Array(r.cells.enumerated()), id: \.offset) { _, c in
                            Text(c).font(Ink.body(8.3)).multilineTextAlignment(.center).frame(width: cell)
                        }
                    }
                    .padding(.vertical, 3)
                    .background(n % 2 == 1 ? Ink.band : Color.clear)
                    .overlay(alignment: .bottom) { Rectangle().fill(Ink.rule).frame(height: 0.5) }
                }
            }
            let cues = drinks.filter(CheatSheet.hasWrittenCue).map { CheatSheet.flightColumn($0.name, in: drinks) + ": " + CheatSheet.cue(for: $0) }
            if !cues.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("CUE").font(Ink.caps(5.8)).foregroundStyle(Ink.accent)
                    Text(cues.joined(separator: "  ")).font(Ink.body(8, .bold)).italic()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 5).padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.band)
            }
        }
        .padding(.top, 4)
        .overlay(alignment: .top) { Rectangle().fill(Ink.text).frame(height: 1) }
    }
}

/// The system share sheet, so the PDF can go to Print, Files, AirDrop or Messages.
struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}


/// Shows the finished sheet before it goes anywhere: scroll the pages, then Print or Share.
struct CheatSheetPreview: View {
    var url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PDFPages(url: url)
                .ignoresSafeArea(edges: .bottom)
                .background(Theme.bg)
                .accessibilityIdentifier("cheat-sheet-preview")
                .safeAreaInset(edge: .bottom) {
                    GoldActionButton(title: "Print", symbol: "printer") { sendToPrinter() }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Theme.bg.opacity(0.94))
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text("Cheat sheet").font(.caps(12)).tracking(2.4).textCase(.uppercase).foregroundStyle(Theme.text)
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") { dismiss() }.foregroundStyle(Theme.gold)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                            .foregroundStyle(Theme.gold)
                            .accessibilityLabel("Share")
                    }
                }
                .toolbarBackground(Theme.bg, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private func sendToPrinter() {
        let p = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = url.deletingPathExtension().lastPathComponent
        p.printInfo = info
        p.printingItem = url
        p.present(animated: true)
    }
}

private struct PDFPages: UIViewRepresentable {
    var url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = PDFDocument(url: url)
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.pageShadowsEnabled = true
        v.backgroundColor = UIColor(red: 0.012, green: 0.012, blue: 0.012, alpha: 1)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}
