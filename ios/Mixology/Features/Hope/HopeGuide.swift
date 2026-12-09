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
/// `large`: three equal round buttons (welcome screen). Otherwise compact icons for the Hope bar.
struct HopeControls: View {
    let voice: CoachVoice
    let line: String
    var large = true
    @AppStorage("hope.guideMuted") private var muted = false

    var body: some View {
        HStack(spacing: large ? 18 : 0) {
            if large {
                circle(muteSymbol, muteLabel, size: 52) { toggleMute() }
                circle(pauseSymbol, pauseLabel, size: 52) { togglePause() }
                circle("arrow.counterclockwise", "Hear that again", size: 52) { voice.replay(line) }
            } else {
                plain("arrow.counterclockwise", "Hear that again") { voice.replay(line) }
                plain(muteSymbol, muteLabel) { toggleMute() }
                circle(pauseSymbol, pauseLabel, size: 44) { togglePause() }
            }
        }
        .onAppear { voice.setMuted(muted) }
    }

    private var muteSymbol: String { muted ? "speaker.slash" : "speaker.wave.2" }
    private var muteLabel: String { muted ? "Unmute Hope" : "Mute Hope" }
    private var pauseSymbol: String { voice.isPaused || !voice.isSpeaking ? "play.fill" : "pause.fill" }
    private var pauseLabel: String { voice.isPaused ? "Resume Hope" : voice.isSpeaking ? "Pause Hope" : "Play Hope again" }

    private func toggleMute() {
        muted.toggle()
        voice.setMuted(muted)
    }

    private func togglePause() {
        if voice.isPaused { voice.resume() }
        else if voice.isSpeaking { voice.pause() }
        else { voice.replay(line) }
    }

    private func plain(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.text)
                .frame(width: 40, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func circle(_ symbol: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size > 48 ? 18 : 13, weight: .light))
                .foregroundStyle(Theme.text)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(size > 48 ? 0.04 : 0.06)))
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Hope's bar, docked at the top of a guided screen: her orb, what she's saying, and her controls.
struct HopeBar: View {
    let voice: CoachVoice
    /// The words shown in the bar (the part of her line that isn't the screen's heading).
    let caption: String
    /// Everything she says on this screen, for replay.
    let line: String

    var body: some View {
        HStack(spacing: 10) {
            HopeOrb(live: voice.isSpeaking && !voice.isPaused, size: 36)
            KaraokeText(text: caption, voice: voice, color: Color(hex: 0xCFCAC1))
                .font(.system(size: 13, weight: .light))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HopeControls(voice: voice, line: line, large: false)
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.gold.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .contain)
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
                        KaraokeText(text: line, voice: voice).font(.system(size: 15, weight: .light))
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

/// Captions that light up word by word as Hope says them. Words she hasn't reached yet sit dimmed;
/// when she isn't saying this text, it shows in full.
struct KaraokeText: View {
    let text: String
    let voice: CoachVoice
    var color: Color = Theme.text

    var body: some View {
        Text(attributed)
            .accessibilityLabel(text)
    }

    private var lit: Int? {
        guard voice.isSpeaking, !voice.caption.isEmpty else { return nil }
        let mine = CaptionTiming.words(text).count
        let all = CaptionTiming.words(voice.caption).count
        // The text may be the tail of a longer line (the Hope bar shows only the part under the heading).
        guard voice.caption == text || voice.caption.hasSuffix(text) else { return nil }
        return min(mine, max(0, voice.spokenWords - (all - mine)))
    }

    private var attributed: AttributedString {
        guard let lit else {
            var a = AttributedString(text)
            a.foregroundColor = color
            return a
        }
        var out = AttributedString()
        for (i, w) in CaptionTiming.words(text).enumerated() {
            var piece = AttributedString(i == 0 ? w : " " + w)
            piece.foregroundColor = i < lit ? color : color.opacity(0.38)
            out.append(piece)
        }
        return out
    }
}
