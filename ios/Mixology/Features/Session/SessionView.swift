import SwiftUI
import SwiftData
import Charts

struct SessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State var model: SessionViewModel
    @State private var hudExpanded = false
    @State private var saved: BarSession?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: model.camera.session).ignoresSafeArea()
            BarOverlay(pose: model.pose, hand: model.hand, kind: model.currentSpec?.kind,
                       workingOnScreenRight: model.workingOnScreenRight, trail: model.trail,
                       tilt: model.snapshot.live[.tilt], failing: !model.cueIsGood && model.stage == .active)
                .ignoresSafeArea()

            switch model.stage {
            case .permission: permissionView
            case .finished:
                SessionSummaryView(model: model, saved: saved) { dismiss() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            default: hud
            }
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: model.stage) { _, s in
            if s == .finished, saved == nil { saved = model.save(into: context) }
        }
        .onChange(of: model.recap) { _, r in
            if let saved, !r.isEmpty { saved.coachRecap = r; try? context.save() }
        }
        .animation(.easeInOut(duration: 0.25), value: model.stage)
        .animation(.spring(duration: 0.3), value: model.milestone)
    }

    private var spec: TechniqueSpec { model.displaySpec }
    private var tints: [String: Tint] { Dictionary(uniqueKeysWithValues: spec.checks.map { ($0.id, $0.tint) }) }

    private var failingMetrics: Set<Metric> {
        guard let last = model.attempts.last, let s = model.attemptSpecs.last, s.kind == spec.kind else { return [] }
        let ids = Set(last.checks.filter { !$0.passed }.map(\.id))
        return Set(s.checks.filter { ids.contains($0.id) }.map(\.metric))
    }

    // MARK: HUD

    private var hud: some View {
        VStack(spacing: 8) {
            topPanel
            if model.stage == .positioning {
                Spacer()
                positioningHint
                Spacer()
            } else {
                if let m = model.milestone { milestoneBanner(m) }
                Spacer(minLength: 0)
            }
            if model.isActionStep, let step = model.currentStep { actionPanel(step) } else { bottomPanel }
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }

    private var topPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                IconButton(symbol: "xmark", label: "End session") {
                    if model.stage == .active && !model.attempts.isEmpty { model.finish() } else { dismiss() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.headerTitle.uppercased()).font(.display(32)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                    Text(model.progressText).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(model.scoreNow)").font(.display(48)).foregroundStyle(Theme.text).contentTransition(.numericText())
                    Text("/100").font(.system(size: 14, weight: .regular)).foregroundStyle(Theme.cyan)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last score \(model.scoreNow) out of 100")
            }
            PhaseTabs(phases: spec.phases, active: model.isActionStep ? -1 : model.snapshot.phaseIndex)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { cards }
                }
                .onChange(of: model.attempts.count) { _, n in withAnimation { proxy.scrollTo(cardFocus, anchor: .center) } }
                .onChange(of: model.stepIndex) { _, _ in withAnimation { proxy.scrollTo(cardFocus, anchor: .center) } }
            }
            HStack(spacing: 8) {
                if let r = model.recipe, model.stage == .active, model.currentStep?.measured == true {
                    Button { model.completeStep() } label: {
                        Text("Skip step").font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.textDim)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Capsule().fill(Theme.hud))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Moves on to the next step of the \(r.name)")
                }
                Spacer()
                IconButton(symbol: model.voice.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                           label: model.voice.enabled ? "Mute Hope" : "Unmute Hope") { model.toggleVoice() }
                IconButton(symbol: "arrow.triangle.2.circlepath.camera", label: "Switch camera") { model.flipCamera() }
                IconButton(symbol: hudExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical",
                           label: hudExpanded ? "Show less" : "Show more") { withAnimation(.spring(duration: 0.3)) { hudExpanded.toggle() } }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.hud))
    }

    private var cardFocus: Int {
        if model.recipe != nil { return model.stepIndex }
        return min(model.targetAttempts, model.attempts.count + 1)
    }

    @ViewBuilder private var cards: some View {
        if let r = model.recipe {
            ForEach(Array(r.steps.enumerated()), id: \.offset) { i, step in
                let attemptIdx = model.stepAttempt[i]
                let a = attemptIdx.map { model.attempts[$0] }
                RepCard(label: step.shortLabel, score: a?.score, checks: a?.checks ?? [],
                        tints: attemptIdx.map { Dictionary(uniqueKeysWithValues: model.attemptSpecs[$0].checks.map { ($0.id, $0.tint) }) } ?? [:],
                        selected: i == model.stepIndex, done: model.stepDone.indices.contains(i) && model.stepDone[i], measured: step.measured)
                    .id(i)
            }
        } else {
            ForEach(1...max(1, model.targetAttempts), id: \.self) { i in
                let a = model.attempts.first { $0.index == i }
                RepCard(label: "attempt \(i)", score: a?.score, checks: a?.checks ?? [], tints: tints,
                        selected: i == model.attempts.count + 1, done: a != nil)
                    .id(i)
            }
        }
    }

    private var positioningHint: some View {
        VStack(spacing: 10) {
            Image(systemName: spec.symbol).font(.brand(50, .regular)).foregroundStyle(Theme.lime)
            Text("Set up your station").font(.display(30)).foregroundStyle(Theme.text)
            Text(spec.cameraHint).font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
            Text("Prop the phone up at chest height. Hope starts as soon as she can see your shoulders and hands.")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.hud))
        .padding(.horizontal, 20)
    }

    private func milestoneBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "trophy.fill")
            Text(text).font(.system(size: 16, weight: .regular))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Capsule().fill(Theme.amber))
        .transition(.scale.combined(with: .opacity))
        .task(id: text) {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation { model.clearMilestone() }
        }
    }

    // MARK: Action step (ice, strain, garnish)

    private func actionPanel(_ step: RecipeStep) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Step \(model.stepIndex + 1)", trailing: "tap when done")
            Text(step.kind == .pour ? "Jigger \(step.shortLabel)" : step.text).font(.display(34)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            if let r = model.recipe, model.stepIndex == r.steps.count - 1 {
                Text("Garnish: \(r.garnish)").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textDim)
            }
            PrimaryButton(title: "Done", symbol: "checkmark") { Haptics.tap(); model.completeStep() }
            cueBanner
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.hud))
        .padding(.bottom, 4)
    }

    // MARK: Measured step

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hudExpanded {
                chart
                if model.attempts.last != nil { attemptNumbers }
            }
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(bigValue).font(.display(64)).foregroundStyle(Theme.text).monospacedDigit().contentTransition(.numericText())
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(spec.bigReadoutLabel).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                    Text(motionLabel).font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.cyan)
                }
            }
            liveList
            if hudExpanded { checksList }
            cueBanner
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.hud))
        .padding(.bottom, 4)
    }

    private var bigValue: String {
        guard let v = model.snapshot.live[spec.bigReadout] else { return "–" }
        return spec.bigReadout.format(v)
    }

    private var motionLabel: String {
        switch spec.kind {
        case .pour:
            return model.snapshot.active ? "target \(Fmt.num(spec.targetMl)) ml" : "bottle level · target \(Fmt.num(spec.targetMl)) ml"
        case .shake, .stir:
            if !model.snapshot.active { return "waiting for you" }
            let t = model.snapshot.live[spec.kind == .shake ? .shakeTime : .stirTime] ?? 0
            let goal = spec.checks.first { $0.id == "time" }
            return goal.map { "\(Int(t)) s of \(Int($0.lower))–\(Int($0.upper)) s" } ?? "\(Int(t)) s"
        }
    }

    private var liveList: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Live", trailing: "now")
            LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
                ForEach(Array(spec.live.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 6) {
                        if i < 2 { NumberBadge(n: i + 1, size: 18) }
                        else { Circle().fill(Theme.tint(row.tint)).frame(width: 8, height: 8).frame(width: 18) }
                        Text(row.label).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        Text(model.snapshot.live[row.metric].map { row.metric.format($0) } ?? "–")
                            .font(.displayBold(20)).foregroundStyle(failingMetrics.contains(row.metric) ? Theme.pink : Theme.tint(row.tint))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(minHeight: 24)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: spec.chartTitle, trailing: Fmt.duration(model.elapsed))
            Chart {
                ForEach(Array(model.history.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("t", p.t), yStart: .value("base", chartDomain.lowerBound), yEnd: .value("v", p.v))
                        .foregroundStyle(Theme.cyan.opacity(0.3))
                    LineMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(Theme.cyan)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                if spec.kind == .pour {
                    RuleMark(y: .value("pour", 50)).foregroundStyle(Theme.lime.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartYScale(domain: chartDomain)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel().foregroundStyle(Theme.textDim) } }
            .frame(height: 84)
        }
    }

    private var chartDomain: ClosedRange<Double> {
        switch spec.kind {
        case .pour: return -10...140
        case .stir: return 0...4
        case .shake:
            let v = model.history.map { abs($0.v) }.max() ?? 0.05
            return -max(0.05, v * 1.2)...max(0.05, v * 1.2)
        }
    }

    private var attemptNumbers: some View {
        let a = model.attempts.last!
        let s = model.attemptSpecs.last ?? spec
        let firstSame = model.attempts.first { $0.kind == a.kind }
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Attempt \(a.index) numbers")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                ForEach(s.live.prefix(4), id: \.metric) { l in
                    StatTile(label: l.label, value: a.values[l.metric].map { l.metric.format($0) } ?? "–")
                }
                if let firstSame, firstSame.index != a.index {
                    StatTile(label: "Score vs attempt \(firstSame.index)", value: (a.score >= firstSame.score ? "+" : "") + "\(a.score - firstSame.score)",
                             tint: a.score >= firstSame.score ? Theme.lime : Theme.pink)
                }
            }
        }
    }

    private var checksList: some View {
        let last = model.attempts.last.flatMap { a in model.attemptSpecs.last?.kind == spec.kind ? a : nil }
        let byId = Dictionary(uniqueKeysWithValues: (last?.checks ?? []).map { ($0.id, $0) })
        return VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: last.map { "Attempt \($0.index) checks" } ?? "Checks", trailing: "scored")
            ForEach(spec.checks) { c in
                HStack(spacing: 8) {
                    let r = byId[c.id]
                    Rectangle().fill(r == nil ? Theme.chip : (r!.passed ? Theme.tint(c.tint) : Theme.pink)).frame(width: 11, height: 11)
                    Text(c.label).font(.system(size: 14, weight: .medium)).foregroundStyle(r == nil ? Theme.textDim : .white)
                    Spacer()
                    Text(r.map { c.metric.format($0.value) } ?? "waiting")
                        .font(.system(size: 14, weight: .regular)).foregroundStyle(r == nil ? Theme.textDim : (r!.passed ? Theme.tint(c.tint) : Theme.pink))
                }
                .frame(minHeight: 22)
            }
        }
    }

    private var cueBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: model.voice.isSpeaking ? "waveform" : (model.cueIsGood ? "checkmark" : "exclamationmark.triangle.fill"))
                .symbolEffect(.variableColor.iterative, isActive: model.voice.isSpeaking)
            Group {
                if model.voice.isSpeaking && !model.voice.caption.isEmpty {
                    KaraokeText(text: model.voice.caption, voice: model.voice, color: .black)
                } else {
                    Text(model.cue.isEmpty ? "Hope is watching" : model.cue)
                }
            }
            .font(.system(size: 16, weight: .regular)).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 12).frame(minHeight: 46)
        .background(Rectangle().fill(model.cueIsGood ? Theme.lime : Theme.amber))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.brand(44)).foregroundStyle(Theme.lime)
            Text("Camera access needed").font(.display(30)).foregroundStyle(Theme.text)
            Text("Mixology watches your hands and arms on the device to coach your pours, shakes and stirs. Video never leaves your phone.")
                .font(.system(size: 16)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
            PrimaryButton(title: "Open Settings", symbol: "gear") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Close") { dismiss() }.foregroundStyle(Theme.textDim).frame(minHeight: 44)
        }
        .padding(24)
    }
}
