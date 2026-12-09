import SwiftUI
import AVFoundation

/// One lesson, start to finish: watch the clip, practise on camera (or tick off a drill), then the result.
struct ShakeLessonView: View {
    let lesson: ShakeLesson
    /// Called when the lesson closes, with the lesson to select next (if one unlocked).
    var onClose: (String?) -> Void

    private enum Phase: Equatable { case watch, practice, complete }

    @State private var store = ShakeSchoolStore.shared
    @State private var voice = CoachVoice()
    @State private var phase: Phase = .watch
    @State private var reward: ShakeReward?
    @State private var tally: StrokeTally?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch phase {
            case .watch:
                ShakeWatchView(lesson: lesson, video: store.video(for: lesson.id), voice: voice,
                               onPractice: { phase = .practice }, onClose: { onClose(nil) })
            case .practice:
                if lesson.style == .drill {
                    ShakeDrillView(lesson: lesson, voice: voice, onDone: { finish(stars: $0, tally: nil) }, onBack: { phase = .watch })
                } else {
                    ShakeCameraPracticeView(lesson: lesson, voice: voice,
                                            onDone: { finish(stars: $0.stars, tally: $0) }, onBack: { phase = .watch })
                }
            case .complete:
                ShakeCompleteView(lesson: lesson, reward: reward, tally: tally,
                                  onContinue: { onClose(reward?.unlocked) },
                                  onRetry: { phase = .practice })
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            CoachVoice.configureAudioSession()
            voice.say(lesson.hope, priority: 2)
        }
        .onDisappear { voice.stop() }
    }

    private func finish(stars: Int, tally: StrokeTally?) {
        self.tally = tally
        reward = store.record(lesson, stars: stars)
        phase = .complete
        Haptics.attempt(score: stars >= 2 ? 90 : 50)
        voice.say(Self.line(stars: stars, tally: tally, reward: reward), priority: 3)
    }

    static func line(stars: Int, tally: StrokeTally?, reward: ShakeReward?) -> String {
        if stars == 0 { return "Not quite. Have another go and keep the tins moving." }
        var s: String
        switch stars {
        case 3: s = "Three stars. That's clean."
        case 2: s = "Two stars, nice work."
        default: s = "Lesson done."
        }
        if let t = tally {
            s += " \(t.onBeat) of \(t.strokes) on the beat."
            if let hint = t.nextStarHint { s += " \(hint)" }
        }
        if reward?.goalMetNow == true { s += " And that's your daily goal." }
        return s
    }
}

// MARK: - Watch

struct ShakeWatchView: View {
    let lesson: ShakeLesson
    let video: URL?
    let voice: CoachVoice
    var onPractice: () -> Void
    var onClose: () -> Void

    @State private var slow = false
    @State private var mirrored = false
    @State private var time = 0.0

    private var activeCue: Int {
        let t = time.truncatingRemainder(dividingBy: max(5, (lesson.cues.last?.at ?? 4) + 1.2))
        return lesson.cues.lastIndex { $0.at <= t } ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Group {
                    if let video {
                        LoopingVideo(url: video, rate: slow ? 0.5 : 1, time: $time)
                    } else {
                        ShakeDemoAnimation(style: lesson.style, tempo: lesson.tempo, time: $time, slow: slow)
                    }
                }
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, Theme.bg], startPoint: .top, endPoint: .bottom).frame(height: 120)
                }

                HStack {
                    IconButton(symbol: "xmark", label: "Close") { onClose() }
                    Spacer()
                    Text(video == nil ? "Demo · video coming" : "Lesson clip")
                        .capsLabel(Theme.textDim, size: 10)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        chip(slow ? "0.5×" : "1×", on: slow) { slow.toggle() }
                        chip("Mirror", on: mirrored) { mirrored.toggle() }
                    }
                    .padding(.bottom, 12)
                }
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                if let unit = ShakeCurriculum.unit(lesson.unitID), let i = unit.lessons.firstIndex(of: lesson) {
                    Text("Unit \(unit.number) · Lesson \(i + 1)").capsLabel(Theme.gold, size: 10)
                }
                Text(lesson.title).font(.display(28)).foregroundStyle(Theme.text)
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(lesson.cues.enumerated()), id: \.offset) { i, cue in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(String(format: "0:%02d", Int(cue.at))).font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(i == activeCue ? Theme.gold : Theme.textFaint)
                            Text(cue.text).font(.system(size: 15))
                                .foregroundStyle(i == activeCue ? Theme.text : Theme.textDim)
                        }
                        .animation(.easeInOut(duration: 0.2), value: activeCue)
                    }
                }
                PrimaryButton(title: lesson.style == .drill ? "Practise the steps" : "Try it on camera",
                              symbol: lesson.style == .drill ? "checklist" : "camera") { onPractice() }
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
    }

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
}

/// A muted, looping video (the Seedance lesson clip).
struct LoopingVideo: UIViewRepresentable {
    let url: URL
    var rate: Float
    @Binding var time: Double

    func makeUIView(context: Context) -> LoopingPlayerView {
        let v = LoopingPlayerView()
        v.onTime = { t in time = t }
        v.load(url, rate: rate)
        return v
    }

    func updateUIView(_ v: LoopingPlayerView, context: Context) {
        v.onTime = { t in time = t }
        if v.url != url { v.load(url, rate: rate) } else { v.setRate(rate) }
    }

    static func dismantleUIView(_ v: LoopingPlayerView, coordinator: ()) { v.stop() }
}

final class LoopingPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var observer: Any?
    private var rate: Float = 1
    private(set) var url: URL?
    var onTime: ((Double) -> Void)?

    func load(_ u: URL, rate r: Float) {
        stop()
        url = u
        rate = r
        let p = AVQueuePlayer()
        p.isMuted = true
        p.preventsDisplaySleepDuringVideoPlayback = true
        looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: u))
        playerLayer.player = p
        playerLayer.videoGravity = .resizeAspectFill
        backgroundColor = .black
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 15), queue: .main) { [weak self] t in
            self?.onTime?(t.seconds)
        }
        player = p
        p.playImmediately(atRate: r)
    }

    func setRate(_ r: Float) {
        guard r != rate else { return }
        rate = r
        player?.rate = r
    }

    func stop() {
        if let o = observer { player?.removeTimeObserver(o) }
        observer = nil
        player?.pause()
        looper = nil
        player = nil
        playerLayer.player = nil
    }
}

/// Stand-in until a lesson's clip is rendered: tins moving in the lesson's rhythm.
struct ShakeDemoAnimation: View {
    let style: ShakeStyle
    let tempo: Double
    @Binding var time: Double
    var slow: Bool

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate * (slow ? 0.5 : 1)
            Canvas { gc, size in
                let hz = style == .alternating ? max(tempo / 2, 0.5) : max(tempo, 0.8)
                let phase = 2 * Double.pi * hz * t
                let amp = size.height * 0.12
                let cy = size.height * 0.45
                func tin(_ x: CGFloat, _ dy: Double) {
                    let r = CGRect(x: x - 26, y: cy - 70 - dy, width: 52, height: 140)
                    gc.fill(Path(roundedRect: r, cornerRadius: 14),
                            with: .linearGradient(Gradient(colors: [Color(hex: 0xE2A47A), Color(hex: 0x9C5B36)]),
                                                  startPoint: CGPoint(x: r.minX, y: r.midY), endPoint: CGPoint(x: r.maxX, y: r.midY)))
                    gc.fill(Path(roundedRect: r.insetBy(dx: 6, dy: 0).offsetBy(dx: 0, dy: -34).intersection(r), cornerRadius: 10),
                            with: .color(.white.opacity(0.08)))
                }
                switch style {
                case .single, .drill:
                    tin(size.width / 2, style == .drill ? amp * 0.15 * sin(phase / 3) : amp * sin(phase))
                case .alternating:
                    tin(size.width * 0.32, amp * sin(phase))
                    tin(size.width * 0.68, amp * sin(phase + .pi))
                case .matched:
                    tin(size.width * 0.32, amp * sin(phase))
                    tin(size.width * 0.68, amp * sin(phase))
                }
            }
            .background(RadialGradient(colors: [Color(hex: 0x2A1A0E), Theme.bg], center: .center, startRadius: 10, endRadius: 420))
            .onChange(of: Int(t * 10)) { _, v in time = Double(v) / 10 }
        }
    }
}

// MARK: - Camera practice

@MainActor
@Observable
final class ShakePracticeModel {
    let lesson: ShakeLesson
    let counter: StrokeCounter
    let camera = CameraPoseService()
    private let voice: CoachVoice

    var pose: Pose?
    var strokes = 0
    var lastOnBeat: Bool?
    var countdown: Int?
    var running = false
    var done = false
    var cameraDenied = false
    var inFrame = false
    var feedback = "Stand back so the camera sees your shoulders and both hands."
    var beat = 0

    private var startTime = CFAbsoluteTimeGetCurrent()
    private var metronome: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var offStreak = 0
    private var lastSpoke = 0.0
    private var lastSeen = 0.0

    init(lesson: ShakeLesson, voice: CoachVoice) {
        self.lesson = lesson
        self.voice = voice
        counter = StrokeCounter(lesson: lesson)
    }

    func start() async {
        guard await CameraPoseService.requestAccess() else { cameraDenied = true; return }
        camera.tracksHands = false
        camera.onPose = { [weak self] p, _ in self?.handle(p) }
        camera.configure(position: .front)
        camera.start()
    }

    func stop() {
        metronome?.cancel()
        countdownTask?.cancel()
        camera.stop()
        camera.onPose = nil
    }

    func restart() {
        metronome?.cancel()
        countdownTask?.cancel()
        counter.reset()
        strokes = 0
        lastOnBeat = nil
        running = false
        done = false
        countdown = nil
        offStreak = 0
    }

    private func beginCountdown() {
        guard countdown == nil, !running, !done else { return }
        countdown = 3
        voice.say("Ready. Three, two, one, shake.", priority: 2)
        countdownTask = Task { [weak self] in
            for n in [3, 2, 1] {
                await MainActor.run { self?.countdown = n }
                try? await Task.sleep(for: .milliseconds(800))
                if Task.isCancelled { return }
            }
            await MainActor.run { self?.go() }
        }
    }

    private func go() {
        countdown = nil
        running = true
        startTime = CFAbsoluteTimeGetCurrent()
        counter.reset()
        feedback = lesson.paced ? "Shake on the beat." : "Fast and hard. Go."
        guard lesson.paced else { return }
        let interval = 1 / lesson.tempo
        metronome = Task { [weak self] in
            while !Task.isCancelled {
                await MainActor.run {
                    guard let self, self.running else { return }
                    self.beat += 1
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                }
                try? await Task.sleep(for: .milliseconds(Int(interval * 1000)))
            }
        }
    }

    private func handle(_ p: Pose?) {
        pose = p
        let now = CFAbsoluteTimeGetCurrent()
        guard let p, let ls = p.p(.leftShoulder), let rs = p.p(.rightShoulder),
              p.has(.leftWrist) || p.has(.rightWrist) else {
            if now - lastSeen > 1.0 { inFrame = false; if !running { feedback = "Stand back so the camera sees your shoulders and both hands." } }
            return
        }
        lastSeen = now
        if !inFrame { inFrame = true; if !running && !done { feedback = "Good, hold your tins ready." } }
        if !running && !done { beginCountdown(); return }
        guard running else { return }

        let width = Double(hypot(ls.x - rs.x, ls.y - rs.y))
        guard width > 0.02 else { return }
        let scale = 38 / width
        let shoulderY = Double(ls.y + rs.y) / 2
        let l = p.p(.leftWrist).map { (shoulderY - Double($0.y)) * scale }
        let r = p.p(.rightWrist).map { (shoulderY - Double($0.y)) * scale }
        let events = counter.feed(t: now - startTime, left: l, right: r)
        for e in events { react(e) }
        strokes = counter.tally.strokes
        if counter.finished { finish() }
    }

    private func react(_ e: StrokeEvent) {
        lastOnBeat = e.onBeat
        UIImpactFeedbackGenerator(style: e.onBeat ? .rigid : .light).impactOccurred()
        offStreak = e.onBeat ? 0 : offStreak + 1
        let now = CFAbsoluteTimeGetCurrent()
        if offStreak >= 3 {
            feedback = Self.correction(lesson)
            if now - lastSpoke > 5 { voice.say(feedback, priority: 2); lastSpoke = now }
            offStreak = 0
        } else if e.onBeat {
            feedback = Self.praise.randomElement() ?? "Good."
        }
    }

    private func finish() {
        running = false
        done = true
        metronome?.cancel()
    }

    func finishEarly() { finish() }

    static let praise = ["On the beat.", "Good rhythm.", "That's it.", "Clean stroke.", "Keep that going."]

    static func correction(_ l: ShakeLesson) -> String {
        switch l.style {
        case .alternating: return "Left up as right comes down. One tin at a time."
        case .matched: return "Move both tins together, same height, same snap."
        default: return l.paced ? "Slow it to the beat. Feel the buzz and stroke with it." : "Faster. Drive the tin and snap it."
        }
    }
}

struct ShakeCameraPracticeView: View {
    let lesson: ShakeLesson
    let voice: CoachVoice
    var onDone: (StrokeTally) -> Void
    var onBack: () -> Void

    @State private var model: ShakePracticeModel

    init(lesson: ShakeLesson, voice: CoachVoice, onDone: @escaping (StrokeTally) -> Void, onBack: @escaping () -> Void) {
        self.lesson = lesson
        self.voice = voice
        self.onDone = onDone
        self.onBack = onBack
        _model = State(initialValue: ShakePracticeModel(lesson: lesson, voice: voice))
    }

    var body: some View {
        ZStack {
            if model.cameraDenied {
                deniedView
            } else {
                CameraPreview(session: model.camera.session).ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                overlay
            }
        }
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: model.done) { _, done in
            if done { onDone(model.counter.tally) }
        }
    }

    private var overlay: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Back to the lesson") { onBack() }
                Spacer()
                Text(lesson.title).capsLabel(Theme.text, size: 11)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            if let n = model.countdown {
                Text("\(n)").font(.display(120)).foregroundStyle(Theme.text)
                    .transition(.scale.combined(with: .opacity))
                    .id(n)
            } else {
                strokeRing
            }

            Spacer()

            VStack(spacing: 14) {
                if model.running, let on = model.lastOnBeat {
                    Text(on ? "On the beat" : "Off the beat")
                        .capsLabel(on ? Color(hex: 0x0A0A0A) : Theme.text, size: 12)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Capsule().fill(on ? Theme.gold : Theme.pink.opacity(0.85)))
                        .animation(.easeOut(duration: 0.15), value: on)
                }
                Text(model.feedback)
                    .font(.system(size: 16)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                if model.running {
                    Button("Finish early") { model.finishEarly() }
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                        .padding(.top, 4)
                }
            }
            .padding(.bottom, 28)
        }
        .animation(.easeInOut(duration: 0.25), value: model.countdown)
    }

    private var strokeRing: some View {
        let target = max(1, lesson.strokes)
        return ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 8)
            Circle().trim(from: 0, to: Double(model.strokes) / Double(target))
                .stroke(Theme.gold, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: model.strokes)
            if lesson.paced && model.running {
                Circle().stroke(Theme.gold.opacity(0.35), lineWidth: 2)
                    .scaleEffect(model.beat % 2 == 0 ? 1.12 : 1.0)
                    .animation(.easeOut(duration: 0.12), value: model.beat)
            }
            VStack(spacing: 2) {
                Text("\(model.strokes)").font(.display(54)).foregroundStyle(Theme.text)
                Text("of \(lesson.strokes) strokes").capsLabel(Theme.textDim, size: 10)
            }
        }
        .frame(width: 190, height: 190)
        .opacity(model.inFrame || model.running ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(model.strokes) of \(lesson.strokes) strokes")
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.system(size: 36, weight: .light)).foregroundStyle(Theme.gold)
            Text("Camera is off").font(.display(26)).foregroundStyle(Theme.text)
            Text("Turn on camera access in Settings so Hope can count your strokes. Or mark this lesson as practised.")
                .font(.system(size: 15)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
            PrimaryButton(title: "Open Settings", symbol: "gear") {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
            Button("Mark as practised") {
                onDone(StrokeTally(strokes: lesson.strokes, onBeat: 0, target: lesson.strokes))
            }
            .font(.system(size: 15)).foregroundStyle(Theme.textDim)
            Button("Back to the lesson") { onBack() }.font(.system(size: 15)).foregroundStyle(Theme.textFaint)
        }
        .padding(28)
    }
}

// MARK: - Drill practice (no stroke counting)

struct ShakeDrillView: View {
    let lesson: ShakeLesson
    let voice: CoachVoice
    var onDone: (Int) -> Void
    var onBack: () -> Void

    @State private var ticked: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Back to the lesson") { onBack() }
                Spacer()
            }
            Text("Do each step").capsLabel(Theme.gold)
            Text(lesson.title).font(.display(30)).foregroundStyle(Theme.text)
            Text("Do it with your tins, then tap the step. Hope reads the next one.")
                .font(.system(size: 15)).foregroundStyle(Theme.textDim)
            VStack(spacing: 10) {
                ForEach(Array(lesson.cues.enumerated()), id: \.offset) { i, cue in
                    Button {
                        Haptics.tap()
                        if ticked.contains(i) { ticked.remove(i) } else {
                            ticked.insert(i)
                            if let next = lesson.cues.indices.first(where: { !ticked.contains($0) }) {
                                voice.say(lesson.cues[next].text, priority: 2)
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: ticked.contains(i) ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22, weight: .light))
                                .foregroundStyle(ticked.contains(i) ? Theme.gold : Theme.textFaint)
                            Text(cue.text).font(.system(size: 16))
                                .foregroundStyle(ticked.contains(i) ? Theme.textDim : Theme.text)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(16)
                        .glass(18)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            PrimaryButton(title: ticked.count == lesson.cues.count ? "Finish lesson" : "Tick every step",
                          symbol: "checkmark") {
                if ticked.count == lesson.cues.count { onDone(3) }
            }
            .opacity(ticked.count == lesson.cues.count ? 1 : 0.5)
        }
        .padding(20)
        .onAppear { if let first = lesson.cues.first { voice.say(first.text, priority: 1) } }
    }
}

// MARK: - Complete

struct ShakeCompleteView: View {
    let lesson: ShakeLesson
    let reward: ShakeReward?
    let tally: StrokeTally?
    var onContinue: () -> Void
    var onRetry: () -> Void

    @State private var shown = false

    var body: some View {
        let stars = reward?.stars ?? 0
        VStack(spacing: 22) {
            Spacer()
            HStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < stars ? "star.fill" : "star")
                        .font(.system(size: i == 1 ? 54 : 42, weight: .light))
                        .foregroundStyle(i < stars ? Theme.gold : Theme.textFaint)
                        .scaleEffect(shown ? 1 : 0.3)
                        .opacity(shown ? 1 : 0)
                        .animation(.spring(response: 0.45, dampingFraction: 0.6).delay(Double(i) * 0.15), value: shown)
                }
            }
            Text(stars > 0 ? "Lesson complete" : "Not quite").capsLabel(Theme.gold)
            Text(lesson.title).font(.display(32)).foregroundStyle(Theme.text)
            if let t = tally {
                Text([t.summary, t.nextStarHint].compactMap { $0 }.joined(separator: " "))
                    .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center).padding(.horizontal, 30)
            }
            if let r = reward, stars > 0 {
                HStack(spacing: 10) {
                    pill("+\(r.xp) XP")
                    if let t = tally { pill("\(t.percentOnBeat)% on beat") }
                    pill("\(r.streak) day streak")
                }
                if let next = r.unlocked.flatMap(ShakeCurriculum.lesson) {
                    HStack(spacing: 12) {
                        Text("GO").font(.caps(11)).foregroundStyle(Theme.gold)
                            .frame(width: 38, height: 38)
                            .background(Circle().stroke(Theme.gold, lineWidth: 1.5))
                        Text("Unlocked \(next.title)").font(.system(size: 15)).foregroundStyle(Theme.text)
                        Spacer()
                    }
                    .padding(14)
                    .glass(18)
                    .padding(.horizontal, 24)
                }
                if r.goalMetNow {
                    Text("Daily goal met: \(ShakeProgress.dailyGoal) of \(ShakeProgress.dailyGoal) lessons")
                        .font(.system(size: 14)).foregroundStyle(Theme.gold)
                }
            }
            Spacer()
            VStack(spacing: 12) {
                PrimaryButton(title: stars > 0 ? "Continue" : "Try again", symbol: stars > 0 ? "arrow.right" : "arrow.counterclockwise") {
                    stars > 0 ? onContinue() : onRetry()
                }
                if stars > 0 && stars < 3 {
                    Button("Try again for \(stars + 1) stars") { onRetry() }
                        .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                } else if stars == 0 {
                    Button("Close") { onContinue() }.font(.system(size: 15)).foregroundStyle(Theme.textDim)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .onAppear { shown = true }
    }

    private func pill(_ s: String) -> some View {
        Text(s).capsLabel(Theme.text, size: 10)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Theme.panelRaised))
            .overlay(Capsule().stroke(Theme.stroke))
    }
}
