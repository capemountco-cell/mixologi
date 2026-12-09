import SwiftUI

/// Hope's presence on screen: a softly glowing gold orb that breathes while she talks.
struct HopeOrb: View {
    var live: Bool
    var size: CGFloat = 200

    var body: some View {
        TimelineView(.animation(paused: !live)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let breathe = live ? 1 + 0.06 * sin(t * 3.6) : 1
            ZStack {
                ForEach(0..<2, id: \.self) { i in
                    let phase = live ? (t / 2.4 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1) : 0.2
                    Circle()
                        .stroke(Theme.gold.opacity(0.5 * (1 - phase)), lineWidth: 1)
                        .scaleEffect(0.8 + 0.8 * phase)
                }
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xF0DDB3), Color(hex: 0xC9A86A), Color(hex: 0x5C4A2A), Color(hex: 0x1A150D)],
                                         center: UnitPoint(x: 0.4, y: 0.32), startRadius: 0, endRadius: size * 0.36))
                    .padding(size * 0.22)
                    .scaleEffect(breathe)
                    .shadow(color: Theme.gold.opacity(live ? 0.35 : 0.15), radius: size * 0.3)
                    .opacity(live ? 1 : 0.6)
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}

/// Mute · pause/resume · replay, used wherever Hope is guiding.
struct HopeControls: View {
    let voice: CoachVoice
    let line: String
    var large = true
    @AppStorage("hope.guideMuted") private var muted = false

    var body: some View {
        HStack(spacing: large ? 28 : 6) {
            round(muted ? "speaker.slash" : "speaker.wave.2", muted ? "Unmute Hope" : "Mute Hope", small: true) {
                muted.toggle()
                voice.setMuted(muted)
            }
            if large {
                round(voice.isPaused ? "play.fill" : "pause.fill", voice.isPaused ? "Resume Hope" : "Pause Hope", small: false) { togglePause() }
                round("arrow.counterclockwise", "Hear that again", small: true) { voice.replay(line) }
            } else {
                round("arrow.counterclockwise", "Hear that again", small: true) { voice.replay(line) }
                round(voice.isPaused ? "play.fill" : "pause.fill", voice.isPaused ? "Resume Hope" : "Pause Hope", small: true) { togglePause() }
            }
        }
        .onAppear { voice.setMuted(muted) }
    }

    private func togglePause() {
        if voice.isPaused { voice.resume() }
        else if voice.isSpeaking { voice.pause() }
        else { voice.replay(line) }
    }

    private func round(_ symbol: String, _ label: String, small: Bool, action: @escaping () -> Void) -> some View {
        let d: CGFloat = small ? (large ? 54 : 44) : 78
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: small ? 18 : 24, weight: .light))
                .foregroundStyle(Theme.text)
                .frame(width: d, height: d)
                .background(Circle().fill(small ? Color.white.opacity(0.04)
                                                : Color(hex: 0x14120E)))
                .overlay(Circle().stroke(small ? Color.white.opacity(0.14) : Theme.gold.opacity(0.5), lineWidth: 1))
                .shadow(color: small ? .clear : Theme.gold.opacity(0.16), radius: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Hope docked at the bottom of a screen: a short spoken tip with captions and her controls.
/// Shown once per screen (keyed by `id`), then remembered as heard.
struct HopeDock: View {
    let id: String
    let line: String
    @AppStorage("hope.guideMuted") private var muted = false
    @State private var voice = CoachVoice()
    @State private var visible = false

    var body: some View {
        Group {
            if visible {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        HopeOrb(live: voice.isSpeaking && !voice.isPaused, size: 40)
                        Text(line).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    HStack {
                        HopeControls(voice: voice, line: line, large: false)
                        Spacer()
                        Button("Got it") { close() }
                            .font(.caps(12)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.gold)
                            .frame(minWidth: 64, minHeight: 44)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(hex: 0x12100E, alpha: 0.96)))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.gold.opacity(0.3), lineWidth: 1))
                .shadow(color: .black.opacity(0.8), radius: 24, y: 10)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            guard !UserDefaults.standard.bool(forKey: "hope.heard." + id) else { return }
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.35)) { visible = true }
            CoachVoice.configureAudioSession()
            voice.setMuted(muted)
            voice.say(line, priority: 3)
        }
        .onDisappear { voice.stop() }
    }

    private func close() {
        voice.stop()
        UserDefaults.standard.set(true, forKey: "hope.heard." + id)
        withAnimation(.easeIn(duration: 0.25)) { visible = false }
    }
}
