import SwiftUI

/// First launch: Hope is on screen straight away and talks you through setup, the camera and the
/// app. Her bar sits at the top of every step (pause, mute, replay); the one action sits at the bottom.
struct OnboardingView: View {
    var onDone: () -> Void
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = BarDefaults.heightCm
    @AppStorage(SettingsKey.handedness) private var handedness = Handedness.right.rawValue
    @AppStorage(SettingsKey.style) private var style = CoachStyle.calm.rawValue
    @State private var page = 0
    @State private var voice = CoachVoice()
    @FocusState private var nameFocused: Bool

    static let steps = ["Welcome", "You", "Camera", "Tour"]

    /// What each step's heading says; Hope says it, then the detail.
    private var heading: String { Self.heading(page) }

    static func heading(_ page: Int) -> String {
        switch page {
        case 0: return "Hi, I'm Hope"
        case 1: return "What should I call you?"
        case 2: return "Set up your phone"
        default: return "Here's your bar"
        }
    }

    private var detail: String { Self.detail(page, name: name) }

    static func detail(_ page: Int, name: String) -> String {
        switch page {
        case 0: return "I'll help you memorise every drink in The Black Door book, and watch your pours, shakes and stirs as you go. Pause or mute me any time."
        case 1: return "And your height and pouring hand, so I can measure you properly and watch the right arm."
        case 2: return "Prop me up about two metres back, at chest height. I only track your arms, and video never leaves this phone."
        default:
            let first = name.trimmingCharacters(in: .whitespaces)
            return "\(first.isEmpty ? "The" : "\(first), the") Book is where you'll memorise the house drinks. Craft is where I coach your technique live."
        }
    }

    private var line: String { Self.spoken(page, name: name) }

    static func spoken(_ page: Int, name: String) -> String {
        let h = heading(page)
        return h + (h.hasSuffix("?") ? " " : ". ") + detail(page, name: name)
    }

    static let prefetchLines = (0..<3).map { spoken($0, name: "") }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if page > 0 {
                HopeBar(voice: voice, caption: detail, line: line)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
            }
            ScrollView {
                Group {
                    switch page {
                    case 0: welcome
                    case 1: aboutYou
                    case 2: camera
                    default: tour
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, page == 0 ? 8 : 22)
                .padding(.bottom, 16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            }
            .scrollDismissesKeyboard(.interactively)

            VStack(spacing: 6) {
                if page == 0 {
                    HopeControls(voice: voice, line: line, large: true).padding(.bottom, 18)
                }
                PrimaryButton(title: buttonTitle) { next() }
                if page == 2 {
                    Button("Not now") { withAnimation { page += 1 } }
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, page == 2 ? 4 : 16)
        }
        .background(LuxeBackground())
        .onAppear {
            CoachVoice.configureAudioSession()
            voice.prefetch(Self.prefetchLines)
        }
        .task(id: page) {
            try? await Task.sleep(for: .milliseconds(page == 0 ? 500 : 250))
            voice.say(line, priority: 3)
        }
        .onDisappear { voice.stop() }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            HStack(spacing: 6) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, s in
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().fill(i <= page ? Theme.gold : Color.white.opacity(0.14)).frame(height: 3)
                        Text(s.uppercased()).font(.caps(9)).tracking(1.6)
                            .foregroundStyle(i == page ? Theme.gold : Theme.textFaint)
                    }
                    .frame(width: 55)
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(page + 1) of \(Self.steps.count), \(Self.steps[page])")
            Spacer()
            if page < Self.steps.count - 1 {
                Button("Skip") { finish() }
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .frame(minWidth: 44, minHeight: 44)
                    .offset(y: -14)
            }
        }
        .padding(.leading, 24).padding(.trailing, 14)
        .padding(.top, 12)
    }

    private var buttonTitle: String {
        switch page {
        case 0: return "Let's begin"
        case 2: return "Allow camera"
        case Self.steps.count - 1: return "Open the bar"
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
        } else if page < Self.steps.count - 1 {
            withAnimation { page += 1 }
        } else {
            finish()
        }
    }

    private func finish() {
        voice.stop()
        onDone()
    }

    // MARK: Steps

    private var status: String {
        if voice.isPaused { return "Paused" }
        if voice.isMuted { return "Muted · captions on" }
        return voice.isSpeaking ? "Speaking" : "Tap play to hear me again"
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            HopeOrb(live: voice.isSpeaking && !voice.isPaused, size: 160)
                .padding(.top, 34)
            HStack(spacing: 8) {
                Circle().fill(voice.isSpeaking && !voice.isPaused ? Theme.gold : Theme.textFaint).frame(width: 6, height: 6)
                Text(status).capsLabel(Theme.gold, size: 10)
            }
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(Theme.gold.opacity(0.08)))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.25), lineWidth: 1))
            VStack(spacing: 14) {
                Text(heading).capsLabel(Theme.textDim, size: 13)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.system(size: 22, weight: .light)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center).lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.display(30)).foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var aboutYou: some View {
        VStack(alignment: .leading, spacing: 22) {
            title(heading)
            TextField("", text: $name, prompt: Text("First name").foregroundStyle(Theme.textFaint))
                .focused($nameFocused)
                .textContentType(.givenName)
                .submitLabel(.done)
                .font(.system(size: 17, weight: .light)).foregroundStyle(Theme.text)
                .padding(.horizontal, 18).frame(minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(nameFocused ? Theme.gold.opacity(0.55) : Theme.stroke, lineWidth: 1))
                .accessibilityLabel("Your first name")
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Height").capsLabel(Theme.textFaint, size: 10)
                    Spacer()
                    Text("\(Int(heightCm))").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.text)
                    Text("cm").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
                Slider(value: $heightCm, in: 120...220, step: 1).tint(Theme.gold)
                    .accessibilityLabel("Height")
                    .accessibilityValue("\(Int(heightCm)) centimetres")
            }
            field("Pouring hand") {
                HStack(spacing: 10) {
                    ForEach([Handedness.left, .right]) { h in
                        choice(h == .left ? "Left" : "Right", symbol: "hand.raised", mirrored: h == .left,
                               selected: handedness == h.rawValue, height: 56, radius: 16) { handedness = h.rawValue }
                    }
                }
            }
            field("How should I coach?") {
                HStack(spacing: 8) {
                    ForEach(CoachStyle.allCases) { s in
                        choice(s.title, selected: style == s.rawValue, height: 48, radius: 24) { style = s.rawValue }
                    }
                }
            }
        }
    }

    private var camera: some View {
        VStack(alignment: .leading, spacing: 22) {
            title(heading)
            BarScene()
                .frame(height: 230)
            VStack(alignment: .leading, spacing: 14) {
                check("Only your arms and hands are tracked")
                check("Nothing is recorded or saved")
                check("Video never leaves this phone")
            }
        }
    }

    private var tour: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(heading)
            tourRow("book.closed", "Book", "Study, quiz and say every house spec before you see it.")
            tourRow("drop", "Craft", "Live coaching on pours, shakes and stirs, rep by rep.")
            tourRow("wineglass", "Recipes", "Build any drink step by step while I measure it.")
            tourRow("chart.line.uptrend.xyaxis", "History", "Every session, score and streak.")
        }
    }

    private func check(_ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.gold)
                .frame(width: 22)
            Text(text).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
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
        VStack(alignment: .leading, spacing: 10) {
            Text(label).capsLabel(Theme.textFaint, size: 10)
            content()
        }
    }

    private func choice(_ title: String, symbol: String? = nil, mirrored: Bool = false, selected: Bool,
                        height: CGFloat, radius: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 16, weight: .light))
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                }
                Text(title).font(.system(size: 15, weight: .light))
            }
            .foregroundStyle(selected ? Theme.text : Theme.textDim)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(selected ? Theme.gold.opacity(0.12) : Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(selected ? Theme.gold.opacity(0.55) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Side view of the set-up: phone on the bar, you about two metres away, arms traced in gold.
private struct BarScene: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let s = w / 358
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y) }
            let faint = Color.white.opacity(0.10)
            var floor = Path(); floor.move(to: p(0, 176)); floor.addLine(to: p(358, 176))
            ctx.stroke(floor, with: .color(faint), lineWidth: 1)
            var bar = Path(); bar.move(to: p(24, 176)); bar.addLine(to: p(120, 176))
            ctx.stroke(bar, with: .color(Color(hex: 0x3A332A)), style: StrokeStyle(lineWidth: 10, lineCap: .round))
            ctx.stroke(Path(roundedRect: CGRect(x: 58 * s, y: 112, width: 20, height: 36), cornerRadius: 4),
                       with: .color(Theme.text), lineWidth: 1.4)
            var stand = Path(); stand.move(to: p(68, 148)); stand.addLine(to: p(68, 172))
            stand.move(to: p(60, 172)); stand.addLine(to: p(76, 172))
            ctx.stroke(stand, with: .color(Theme.textFaint), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            var view = Path(); view.move(to: p(80, 122)); view.addLine(to: p(262, 54))
            view.move(to: p(80, 138)); view.addLine(to: p(262, 186))
            ctx.stroke(view, with: .color(Theme.gold.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            let body = Color(hex: 0x2A2621)
            ctx.fill(Path(ellipseIn: CGRect(x: 255 * s, y: 51, width: 30, height: 30)), with: .color(body))
            ctx.fill(Path(roundedRect: CGRect(x: 248 * s, y: 80, width: 44, height: 82), cornerRadius: 14), with: .color(body))
            var arms = Path()
            arms.move(to: p(252, 98)); arms.addLine(to: p(238, 128)); arms.addLine(to: p(260, 134))
            arms.move(to: p(288, 98)); arms.addLine(to: p(300, 126)); arms.addLine(to: p(280, 134))
            ctx.stroke(arms, with: .color(Theme.gold), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            for q in [p(260, 134), p(280, 134)] {
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3.5, y: q.y - 3.5, width: 7, height: 7)), with: .color(Theme.gold))
            }
            var dim = Path(); dim.move(to: p(90, 204)); dim.addLine(to: p(250, 204))
            dim.move(to: p(90, 199)); dim.addLine(to: p(90, 209)); dim.move(to: p(250, 199)); dim.addLine(to: p(250, 209))
            ctx.stroke(dim, with: .color(Theme.textFaint), lineWidth: 1)
        }
        .overlay(alignment: .top) {
            HStack {
                Text("Phone on the bar").capsLabel(Theme.textFaint, size: 10)
                Spacer()
                Text("Arms tracked").capsLabel(Theme.gold, size: 10)
            }
            .padding(.horizontal, 22).padding(.top, 18)
        }
        .overlay(alignment: .top) {
            Text("≈ 2 m").capsLabel(Color(hex: 0xCFCAC1), size: 11)
                .padding(.horizontal, 10).background(Theme.panel)
                .padding(.top, 196)
        }
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel("Phone on the bar facing you, about two metres away, framing you from the waist up")
    }
}
