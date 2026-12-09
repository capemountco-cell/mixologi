import SwiftUI

/// Why a live talk was opened.
struct HopeTalkRequest: Identifiable {
    let id = UUID()
    var purpose: HopeContext.Purpose
    var title: String

    static let quiz = HopeTalkRequest(purpose: .quiz, title: "Spoken quiz")
    static func recite(_ d: HouseDrink) -> HopeTalkRequest { HopeTalkRequest(purpose: .recite(d.id), title: "Say \(d.name)") }
    static func ask(_ d: HouseDrink) -> HopeTalkRequest { HopeTalkRequest(purpose: .ask(d.id), title: d.name) }
}

/// Talk to Hope out loud: she listens, answers in her own voice, and her words light up as she says them.
struct TalkToHopeView: View {
    let request: HopeTalkRequest
    @State private var live = HopeLive()
    @AppStorage("hope.guideMuted") private var muted = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton(symbol: "xmark", label: "End") { live.stop(); dismiss() }
                Spacer()
                Text(request.title).capsLabel(Theme.textDim)
                Spacer()
                IconButton(symbol: muted ? "speaker.slash" : "speaker.wave.2", label: muted ? "Unmute Hope" : "Mute Hope") {
                    muted.toggle()
                    live.voice.setMuted(muted)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)

            HopeOrb(live: live.voice.isSpeaking || live.phase == .hearing, size: 150)
                .padding(.top, 10)
            Text(status).capsLabel(statusColor).padding(.top, 2)
                .accessibilityAddTraits(.updatesFrequently)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(live.lines) { l in bubble(l).id(l.id) }
                        if !live.drafting.isEmpty {
                            Text(live.drafting).font(.system(size: 17, weight: .light)).foregroundStyle(Theme.textDim)
                                .frame(maxWidth: .infinity, alignment: .leading).id("draft")
                        }
                    }
                    .padding(20)
                }
                .onChange(of: live.lines.count) { _, _ in
                    if let id = live.lines.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }

            controls.padding(.horizontal, 20).padding(.bottom, 16)
        }
        .background(LuxeBackground())
        .task {
            live.voice.setMuted(muted)
            let drinks = TeamStore.shared.drinks
            await live.start(context: HopeContext.context(request.purpose, drinks: drinks),
                             opening: HopeContext.opening(request.purpose, drinks: drinks))
        }
        .onDisappear { live.stop() }
    }

    private var status: String {
        switch live.phase {
        case .idle: return "Tap the mic to talk"
        case .connecting: return "Connecting…"
        case .listening: return live.micOn ? "Listening" : "Mic paused"
        case .hearing: return "Hearing you"
        case .thinking: return "Thinking"
        case .speaking: return muted ? "Hope is answering · muted" : "Hope is answering"
        case .failed: return "Couldn't connect"
        }
    }

    private var statusColor: Color {
        switch live.phase {
        case .hearing, .speaking: return Theme.gold
        case .failed: return Theme.pink
        default: return Theme.textDim
        }
    }

    @ViewBuilder
    private func bubble(_ l: HopeLive.Line) -> some View {
        if l.fromHope {
            let current = l.id == live.lines.last(where: \.fromHope)?.id
            Group {
                if current { KaraokeText(text: l.text, voice: live.voice) } else { Text(l.text).foregroundStyle(Theme.text) }
            }
            .font(.system(size: 18, weight: .light))
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(l.text)
                .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panelRaised))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("You said: \(l.text)")
        }
    }

    @ViewBuilder
    private var controls: some View {
        if case let .failed(message) = live.phase {
            VStack(spacing: 12) {
                Text(message).font(.system(size: 14)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
                PrimaryButton(title: "Try again", symbol: "arrow.clockwise") {
                    Task {
                        let drinks = TeamStore.shared.drinks
                        await live.start(context: HopeContext.context(request.purpose, drinks: drinks),
                                         opening: HopeContext.opening(request.purpose, drinks: drinks))
                    }
                }
            }
        } else {
            HStack(spacing: 28) {
                round(symbol: "forward.end", label: "Stop Hope and talk", size: 52, enabled: live.voice.isSpeaking) { live.interrupt() }
                Button { live.micOn.toggle() } label: {
                    Image(systemName: live.micOn ? "mic.fill" : "mic.slash")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(live.micOn ? Color.black : Theme.text)
                        .frame(width: 84, height: 84)
                        .background(Circle().fill(live.micOn ? Theme.gold : Theme.panelRaised))
                        .overlay(Circle().stroke(Theme.gold.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(live.micOn ? "Pause the mic" : "Turn the mic on")
                round(symbol: "stop.fill", label: "End the talk", size: 52, enabled: true) { live.stop(); dismiss() }
            }
        }
    }

    private func round(symbol: String, label: String, size: CGFloat, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .light)).foregroundStyle(Theme.text)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.05)))
                .overlay(Circle().stroke(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
