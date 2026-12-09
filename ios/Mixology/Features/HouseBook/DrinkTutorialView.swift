import SwiftUI

/// "Watch the build": a house drink step by step, each step a looping bird's-eye Seedance clip with Hope reading it.
/// Steps without a clip yet show the drink photo. Team leads can render and approve the step clips from here.
struct DrinkTutorialView: View {
    let drink: HouseDrink
    var onRecite: () -> Void
    var onBuild: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.voiceOn) private var voiceOn = true
    @State private var store = ShakeSchoolStore.shared
    @State private var voice = CoachVoice()
    @State private var step = 0
    @State private var slow = false
    @State private var time = 0.0
    @State private var busy = false

    private var count: Int { drink.steps.count }
    private var isLast: Bool { step == count - 1 }
    private func id(_ n: Int) -> String? { DrinkTutorial.clipID(drinkID: drink.id, step: n) }
    private func clip(_ n: Int) -> ShakeSchoolStore.Clip? { id(n).flatMap { store.clips[$0] } }
    private func video(_ n: Int) -> URL? { id(n).flatMap { store.video(for: $0) } }
    private var anyRendering: Bool { drink.steps.indices.contains { clip($0)?.isRendering == true } }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                TabView(selection: $step) {
                    ForEach(drink.steps.indices, id: \.self) { n in
                        stage(n).tag(n)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, Theme.bg], startPoint: .top, endPoint: .bottom).frame(height: 110)
                        .allowsHitTesting(false)
                }

                HStack {
                    IconButton(symbol: "xmark", label: "Close") { dismiss() }
                    Spacer()
                    Text(video(step) == nil ? "Overhead · clip coming" : "Overhead view")
                        .capsLabel(Theme.textDim, size: 10)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        if video(step) != nil { chip(slow ? "0.5×" : "1×", on: slow) { slow.toggle() } }
                        chip("Hope", on: voiceOn) { voiceOn.toggle(); if voiceOn { read() } else { voice.stop() } }
                    }
                    .padding(.bottom, 10)
                }
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(drink.steps.indices, id: \.self) { n in
                        Capsule().fill(n <= step ? Theme.gold : Theme.stroke).frame(height: 3)
                    }
                }
                Text("\(drink.name) · Step \(step + 1) of \(count)").capsLabel(Theme.gold, size: 10)
                Text(drink.steps.indices.contains(step) ? drink.steps[step] : "")
                    .font(.display(26)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 66, alignment: .topLeading)
                    .animation(.easeInOut(duration: 0.2), value: step)

                if store.isLead { leadRow }
                if let e = store.error, store.isLead { Text(e).font(.system(size: 12)).foregroundStyle(Theme.textDim) }

                if isLast {
                    HStack(spacing: 10) {
                        secondary("Say it to Hope", "waveform") { voice.stop(); dismiss(); after { onRecite() } }
                        secondary("Again", "arrow.counterclockwise") { step = 0 }
                    }
                    PrimaryButton(title: "Build it with Hope", symbol: "camera") { voice.stop(); dismiss(); after { onBuild() } }
                } else {
                    HStack(spacing: 10) {
                        secondary("Back", "chevron.left") { step = max(0, step - 1) }
                            .opacity(step == 0 ? 0.35 : 1).disabled(step == 0)
                        PrimaryButton(title: "Next step", symbol: "chevron.right") { step = min(count - 1, step + 1) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { CoachVoice.configureAudioSession(); read() }
        .onChange(of: step) { _, _ in Haptics.tap(); read() }
        .onDisappear { voice.stop() }
        .task {
            await store.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(anyRendering ? 15 : 60))
                if anyRendering { await store.refresh() }
            }
        }
    }

    // MARK: Stage

    @ViewBuilder private func stage(_ n: Int) -> some View {
        ZStack {
            if n == step, let url = video(n) {
                LoopingVideo(url: url, rate: slow ? 0.5 : 1, time: $time)
            } else {
                ZStack {
                    if let p = drink.photo {
                        Image(p).resizable().scaledToFill().blur(radius: 6).opacity(0.45)
                    }
                    Color.black.opacity(0.35)
                    VStack(spacing: 14) {
                        NumberBadge(n: n + 1, size: 54)
                        if clip(n)?.isRendering == true {
                            HStack(spacing: 8) { ProgressView().tint(Theme.gold); Text("Rendering").capsLabel(Theme.textDim, size: 10) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    // MARK: Leads

    @ViewBuilder private var leadRow: some View {
        let c = clip(step)
        let missing = drink.steps.indices.filter { n in
            guard let k = clip(n) else { return true }
            return k.status == "failed"
        }
        HStack(spacing: 8) {
            if let c, c.isReady, store.canGenerate || store.isLead {
                leadChip(c.approved == true ? "Hide" : "Approve", c.approved == true ? "eye.slash" : "checkmark") {
                    if let i = id(step) { await store.approve(i, c.approved != true) }
                }
            }
            if store.canGenerate, c?.isRendering != true {
                leadChip(c == nil ? "Render step" : "Re-render", "sparkles") { await render([step]) }
            }
            if store.canGenerate, missing.count > 1 {
                leadChip("Render all \(missing.count)", "square.stack.3d.down.right") { await render(missing) }
            }
            Spacer(minLength: 0)
            Text("\(DrinkTutorial.readyCount(drink) { store.clips[$0]?.isReady == true })/\(count) clips")
                .capsLabel(Theme.textFaint, size: 9)
        }
        .disabled(busy)
    }

    private func render(_ steps: [Int]) async {
        busy = true
        defer { busy = false }
        for (k, n) in steps.enumerated() {
            guard let i = id(n) else { continue }
            if k > 0 { try? await Task.sleep(for: .seconds(12)) } // the video service throttles bursts
            await store.generate(i, extra: DrinkTutorial.renderFields(for: drink, step: n))
            if store.error != nil { break }
        }
    }

    // MARK: Bits

    private func read() {
        guard voiceOn else { return }
        voice.stop()
        voice.say(DrinkTutorial.spoken(drink, step: step), priority: 3)
    }

    private func after(_ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: f) }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caps(11)).tracking(1.5)
                .foregroundStyle(on ? Color(hex: 0x0A0A0A) : Theme.text)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(on ? Theme.gold : Color.black.opacity(0.55)))
                .overlay(Capsule().stroke(Color.white.opacity(on ? 0 : 0.14)))
        }
        .buttonStyle(.plain)
    }

    private func leadChip(_ title: String, _ symbol: String, _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11))
                Text(title).font(.caps(10)).tracking(1)
            }
            .foregroundStyle(Theme.gold)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Capsule().fill(Theme.panel))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.3), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func secondary(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .light))
                Text(title).font(.caps(11)).tracking(2).textCase(.uppercase)
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(Theme.panel))
            .overlay(Capsule().stroke(Theme.stroke, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}
