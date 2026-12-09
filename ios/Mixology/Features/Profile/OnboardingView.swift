import SwiftUI

/// First launch: Hope is on screen straight away and talks you through setup, the camera and the
/// app. She can be paused, muted or replayed at any point; captions always show what she says.
struct OnboardingView: View {
    var onDone: () -> Void
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = BarDefaults.heightCm
    @AppStorage(SettingsKey.handedness) private var handedness = Handedness.right.rawValue
    @AppStorage(SettingsKey.style) private var style = CoachStyle.calm.rawValue
    @State private var page = 0
    @State private var voice = CoachVoice()
    @FocusState private var nameFocused: Bool

    private let pages = 4

    static let lines = [
        "Hi, I'm Hope, your bar teacher. I'll help you memorise every drink in The Black Door house book, and watch your pours, shakes and stirs as you go. You can pause or mute me any time.",
        "First, what should I call you? Tell me your height and which hand you pour with, so I can measure you properly and watch the right arm.",
        "Now the camera. Prop your phone at the bar, about two metres back, so I can see you from the waist up with both hands. I only watch your arms. Video never leaves your phone.",
    ]

    private var line: String {
        if page < Self.lines.count { return Self.lines[page] }
        let first = name.trimmingCharacters(in: .whitespaces)
        return "You're all set\(first.isEmpty ? "" : ", \(first)"). The Book is where you'll memorise the house drinks, and Craft is where I coach your technique live. Open the bar when you're ready."
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<pages, id: \.self) { i in
                        Capsule().fill(i <= page ? Theme.gold : Color.white.opacity(0.14)).frame(width: 22, height: 3)
                    }
                }
                .accessibilityElement().accessibilityLabel("Step \(page + 1) of \(pages)")
                Spacer()
                if page < pages - 1 {
                    Button("Skip intro") { finish() }
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            ScrollView {
                VStack(spacing: 26) {
                    Group {
                        switch page {
                        case 0: welcome
                        case 1: aboutYou
                        case 2: camera
                        default: tour
                        }
                    }
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)

            VStack(spacing: 16) {
                HopeControls(voice: voice, line: line, large: page == 0)
                    .frame(maxWidth: .infinity, alignment: page == 0 ? .center : .leading)
                PrimaryButton(title: buttonTitle, symbol: page == pages - 1 ? "play.fill" : "arrow.right") { next() }
                Text("Captions always on · Hope can be paused or muted any time")
                    .font(.system(size: 11)).foregroundStyle(Theme.textFaint)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .background(LuxeBackground())
        .onAppear {
            CoachVoice.configureAudioSession()
            voice.prefetch(Self.lines)
        }
        .task(id: page) {
            try? await Task.sleep(for: .milliseconds(page == 0 ? 500 : 250))
            voice.say(line, priority: 3)
        }
        .onDisappear { voice.stop() }
    }

    private var buttonTitle: String {
        switch page {
        case 2: return "Allow camera"
        case pages - 1: return "Open the bar"
        case 0: return "Next"
        default: return "Continue"
        }
    }

    private func next() {
        nameFocused = false
        if page == 2 {
            Task {
                _ = await CameraPoseService.requestAccess()
                withAnimation { page += 1 }
            }
        } else if page < pages - 1 {
            withAnimation { page += 1 }
        } else {
            finish()
        }
    }

    private func finish() {
        voice.stop()
        Task {
            _ = await CameraPoseService.requestAccess()
            onDone()
        }
    }

    // MARK: Chapters

    private var caption: some View {
        Text(line)
            .font(.system(size: page == 0 ? 25 : 19, weight: .light))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(page == 0 ? .center : .leading)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: page == 0 ? .center : .leading)
            .id(line)
            .transition(.opacity)
    }

    private var hopeStatus: String {
        if voice.isPaused { return "Hope · paused" }
        if voice.isMuted { return "Hope · muted, captions only" }
        return voice.isSpeaking ? "Hope is speaking" : "Hope"
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            HopeOrb(live: voice.isSpeaking && !voice.isPaused, size: 200)
                .padding(.top, 30)
            Text("Hope · your bar teacher").capsLabel(Theme.gold)
            caption
            Text(hopeStatus).capsLabel(Theme.textFaint, size: 10)
        }
    }

    private func hopeHeader(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                HopeOrb(live: voice.isSpeaking && !voice.isPaused, size: 34)
                Text(hopeStatus).capsLabel(voice.isSpeaking && !voice.isPaused ? Theme.gold : Theme.textFaint)
            }
            caption
            Text(title).font(.display(34)).foregroundStyle(Theme.text).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var aboutYou: some View {
        VStack(alignment: .leading, spacing: 22) {
            hopeHeader("Let's get to know you")
            field("Your name") {
                TextField("", text: $name, prompt: Text("First name").foregroundStyle(Theme.textFaint))
                    .focused($nameFocused)
                    .textContentType(.givenName)
                    .font(.system(size: 17, weight: .light)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 18).frame(minHeight: 56)
                    .glass(16)
            }
            field("Height") {
                VStack(spacing: 6) {
                    HStack {
                        Text("\(Int(heightCm)) cm").font(.display(28)).foregroundStyle(Theme.text)
                        Spacer()
                    }
                    Slider(value: $heightCm, in: 120...220, step: 1).tint(Theme.gold)
                }
                .padding(16).glass(16)
            }
            field("Pouring hand") {
                HStack(spacing: 10) {
                    ForEach([Handedness.left, .right]) { h in
                        choice(h == .left ? "Left" : "Right", selected: handedness == h.rawValue) { handedness = h.rawValue }
                    }
                }
            }
            field("Hope's style") {
                HStack(spacing: 10) {
                    ForEach(CoachStyle.allCases) { s in
                        choice(s.title, selected: style == s.rawValue) { style = s.rawValue }
                    }
                }
            }
        }
    }

    private var camera: some View {
        VStack(alignment: .leading, spacing: 22) {
            FramingGuide()
                .frame(height: 300)
                .frame(maxWidth: .infinity)
            hopeHeader("Set up the camera")
        }
    }

    private var tour: some View {
        VStack(alignment: .leading, spacing: 18) {
            hopeHeader("Here's your bar")
            tourRow("book.closed", "Book", "The Black Door house drinks. Study, quiz and say every spec before you see it.")
            tourRow("drop", "Craft", "Live coaching on pours, shakes and stirs, with Hope talking you through each rep.")
            tourRow("wineglass", "Recipes", "Build any drink step by step while Hope measures it.")
            tourRow("chart.line.uptrend.xyaxis", "History", "Every session, score and streak.")
        }
    }

    private func tourRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.gold)
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.gold.opacity(0.35), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(18)
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).capsLabel(Theme.textFaint, size: 10)
            content()
        }
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .light))
                .foregroundStyle(selected ? Theme.text : Theme.textDim)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? Theme.gold.opacity(0.12) : Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? Theme.gold.opacity(0.55) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Simple framing diagram: a figure from the waist up inside a dashed frame, arms traced in gold.
private struct FramingGuide: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let frame = CGRect(x: w / 2 - 95, y: 16, width: 190, height: h - 52)
            ctx.stroke(Path(roundedRect: frame, cornerRadius: 24), with: .color(Theme.gold.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 1.2, dash: [6, 7]))
            let cx = w / 2
            let line = Color.white.opacity(0.55)
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 26, y: 50, width: 52, height: 52)), with: .color(line), lineWidth: 1.4)
            var body = Path()
            body.move(to: CGPoint(x: cx, y: 102)); body.addLine(to: CGPoint(x: cx, y: 196))
            body.move(to: CGPoint(x: cx - 44, y: 136)); body.addLine(to: CGPoint(x: cx, y: 124)); body.addLine(to: CGPoint(x: cx + 44, y: 136))
            ctx.stroke(body, with: .color(line), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            var arms = Path()
            arms.move(to: CGPoint(x: cx - 44, y: 136)); arms.addLine(to: CGPoint(x: cx - 66, y: 186))
            arms.move(to: CGPoint(x: cx + 44, y: 136)); arms.addLine(to: CGPoint(x: cx + 72, y: 170))
            ctx.stroke(arms, with: .color(Theme.gold), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            for p in [CGPoint(x: cx - 66, y: 186), CGPoint(x: cx + 72, y: 170)] {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Theme.gold))
            }
        }
        .overlay(alignment: .bottom) {
            Text("Waist up · both hands in frame").capsLabel(Theme.textFaint, size: 10).padding(.bottom, 8)
        }
        .glass(28)
        .accessibilityElement()
        .accessibilityLabel("Frame yourself from the waist up with both hands visible")
    }
}
