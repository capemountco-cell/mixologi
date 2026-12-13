import SwiftUI

/// The intro shown while the app starts from scratch: the Mixology wordmark draws in as fine
/// outlines, fills from grey to white, then glows. It never shows when the app comes back
/// from the background, because nothing needs loading then.
struct LaunchIntroView: View {
    /// True once startup work is done; the intro leaves after its animation and this.
    var loaded: Bool
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draw: CGFloat = 0
    @State private var grey: Double = 0
    @State private var white: Double = 0
    @State private var glow: Double = 0
    @State private var played = false
    @State private var finished = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZStack {
                ForEach(WordmarkOutline.parts.indices, id: \.self) { i in
                    WordmarkShape(path: WordmarkOutline.parts[i])
                        .trim(from: 0, to: draw)
                        .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 0.7, lineCap: .round, lineJoin: .round))
                }
                .opacity(1 - white * 0.85)
                WordmarkShape(path: WordmarkOutline.whole)
                    .fill(Color(white: 0.42), style: FillStyle(eoFill: true))
                    .opacity(grey)
                WordmarkShape(path: WordmarkOutline.whole)
                    .fill(Color.white, style: FillStyle(eoFill: true))
                    .opacity(white)
            }
            .frame(width: 280, height: 28)
            .shadow(color: .white.opacity(0.5 * glow), radius: 10 * glow)
            .shadow(color: .white.opacity(0.22 * glow), radius: 30 * glow)
        }
        .accessibilityElement()
        .accessibilityLabel("Mixology")
        .task { await play() }
        .onChange(of: loaded) { _, _ in finishIfReady() }
    }

    private func play() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) { white = 1 }
            try? await Task.sleep(for: .seconds(0.6))
        } else {
            withAnimation(.easeInOut(duration: 0.7)) { draw = 1 }
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.easeIn(duration: 0.3)) { grey = 1 }
            try? await Task.sleep(for: .seconds(0.3))
            withAnimation(.easeOut(duration: 0.3)) { white = 1 }
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(.easeOut(duration: 0.5)) { glow = 1 }
            try? await Task.sleep(for: .seconds(0.55))
        }
        played = true
        finishIfReady()
    }

    private func finishIfReady() {
        guard played, loaded, !finished else { return }
        finished = true
        onFinish()
    }
}

/// Startup work the intro covers on a cold launch, capped so a slow network never holds the app.
enum LaunchLoader {
    /// Once per process: SwiftUI may rebuild the root view, but the intro only plays at launch.
    static var played = false

    @MainActor static func run(limit: Double = 3.5) async {
        await withTaskGroup(of: Void.self) { g in
            g.addTask { @MainActor in
                // The house book shows the team's latest specs as soon as the intro lifts.
                if TeamStore.shared.team != nil { await TeamStore.shared.refresh() }
            }
            g.addTask { try? await Task.sleep(for: .seconds(limit)) }
            await g.next()
            g.cancelAll()
        }
    }
}
