import SwiftUI
import SwiftData
import Charts

private struct LiveRow: Identifiable {
    var badge: Int?
    var spec: LiveMetricSpec
    var id: Metric { spec.metric }
}

struct SessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State var model: SessionViewModel
    @State private var hudExpanded = false
    @State private var saved: WorkoutSession?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: model.camera.session).ignoresSafeArea()
            SkeletonOverlay(pose: model.pose, spec: model.spec, trail: model.wristTrail, failing: failingMetrics)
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
    }

    private var failingMetrics: Set<Metric> {
        guard let last = model.reps.last else { return [] }
        let ids = Set(last.checks.filter { !$0.passed }.map(\.id))
        return Set(model.spec.checks.filter { ids.contains($0.id) }.map(\.metric))
    }

    // MARK: HUD

    private var hud: some View {
        VStack(spacing: 8) {
            topPanel
            if case let .countdown(n) = model.stage {
                Spacer()
                Text("\(n)").font(.display(160)).foregroundStyle(Theme.lime).shadow(radius: 12)
                    .contentTransition(.numericText()).id(n)
                Spacer()
            } else if model.stage == .positioning {
                Spacer()
                positioningHint
                Spacer()
            } else {
                if let m = model.milestone { milestoneBanner(m) }
                Spacer(minLength: 0)
            }
            bottomPanel
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }

    private var topPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                IconButton(symbol: "xmark", label: "End session") {
                    if model.stage == .active && !model.reps.isEmpty { model.finish() } else { dismiss() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.spec.name.uppercased()).font(.display(32)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                    Text("side view, rep \(max(1, model.currentRep)) of \(model.target)")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(model.scoreNow)").font(.display(48)).foregroundStyle(Theme.text).contentTransition(.numericText())
                    Text("/100").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.cyan)
                }
                .accessibilityLabel("Last rep score \(model.scoreNow) out of 100")
            }
            PhaseTabs(phases: model.spec.phases, active: model.snapshot.phaseIndex)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(1...model.target, id: \.self) { i in
                            let r = model.reps.first { $0.index == i }
                            RepCard(index: i, score: r?.score, checks: r?.checks ?? [], tints: tints, selected: i == model.currentRep)
                                .id(i)
                        }
                    }
                }
                .onChange(of: model.reps.count) { _, n in withAnimation { proxy.scrollTo(min(model.target, n + 1), anchor: .center) } }
            }
            HStack(spacing: 8) {
                Spacer()
                IconButton(symbol: model.voice.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                           label: model.voice.enabled ? "Mute coach" : "Unmute coach") { model.toggleVoice() }
                IconButton(symbol: "arrow.triangle.2.circlepath.camera", label: "Switch camera") { model.flipCamera() }
                IconButton(symbol: hudExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical",
                           label: hudExpanded ? "Show less" : "Show more") { withAnimation(.spring(duration: 0.3)) { hudExpanded.toggle() } }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.panel.opacity(0.88)))
    }

    private var tints: [String: Tint] { Dictionary(uniqueKeysWithValues: model.spec.checks.map { ($0.id, $0.tint) }) }

    private var positioningHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.stand").font(.system(size: 54, weight: .bold)).foregroundStyle(Theme.lime)
            Text("Get in position").font(.display(30)).foregroundStyle(.white)
            Text(model.spec.cameraHint).font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
            Text("The coach starts automatically once your whole body is visible.")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.panel.opacity(0.85)))
        .padding(.horizontal, 20)
    }

    private func milestoneBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "trophy.fill")
            Text(text).font(.system(size: 16, weight: .bold))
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

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hudExpanded {
                chart
                repNumbers
            }
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(bigValue).font(.display(64)).foregroundStyle(.white).monospacedDigit().contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 2) {
                    Text(bigUnit).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textDim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.spec.bigReadout == nil ? "bar speed now" : model.spec.bigReadoutLabel)
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textDim)
                    Text(motionLabel).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.cyan)
                }
            }
            liveList
            if hudExpanded { checksList }
            cueBanner
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(Theme.panel.opacity(0.88)))
        .padding(.bottom, 4)
    }

    private var bigValue: String {
        if let m = model.spec.bigReadout, let v = model.metrics[m] { return Fmt.num(v) + "°" }
        if model.spec.bigReadout != nil { return "–" }
        return Fmt.speed(model.snapshot.speed)
    }

    private var bigUnit: String { model.spec.bigReadout == nil ? "m/s" : "" }

    private var motionLabel: String {
        let v = model.snapshot.speed
        if abs(v) < 0.05 { return model.spec.bigReadout == nil ? "bar still" : "still" }
        return v > 0 ? "moving up" : "moving down"
    }

    private var liveList: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        var n = 0
        var rows: [LiveRow] = []
        for m in model.spec.live {
            if m.anchor != nil { n += 1; rows.append(LiveRow(badge: n, spec: m)) } else { rows.append(LiveRow(badge: nil, spec: m)) }
        }
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Live", trailing: "now")
            LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
                ForEach(rows) { row in
                    HStack(spacing: 6) {
                        if let b = row.badge { NumberBadge(n: b, size: 18) }
                        else { Circle().fill(Theme.tint(row.spec.tint)).frame(width: 8, height: 8).frame(width: 18) }
                        Text(row.spec.label).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        Text(model.metrics[row.spec.metric].map { row.spec.metric.format($0) } ?? "–")
                            .font(.displayBold(20)).foregroundStyle(failingMetrics.contains(row.spec.metric) ? Theme.pink : Theme.tint(row.spec.tint))
                            .monospacedDigit()
                    }
                    .frame(minHeight: 24)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: model.spec.chartTitle, trailing: Fmt.duration(model.elapsed))
            let pts = model.history
            Chart {
                ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("t", p.t), yStart: .value("base", areaBase), yEnd: .value("v", p.signal))
                        .foregroundStyle(Theme.cyan.opacity(0.35))
                    LineMark(x: .value("t", p.t), y: .value("v", p.signal)).foregroundStyle(Theme.cyan)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
            }
            .chartYScale(domain: chartDomain)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel().foregroundStyle(Theme.textDim) } }
            .frame(height: 84)
            Chart {
                ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                    BarMark(x: .value("t", p.t), y: .value("speed", p.speed), width: 2)
                        .foregroundStyle(p.speed >= 0 ? Theme.pink : Color.white.opacity(0.45))
                }
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: -1.2...1.2)
            .frame(height: 30)
        }
    }

    private var chartDomain: ClosedRange<Double> {
        let r = model.spec.rest(heightCm: model.heightCm), p = model.spec.peak(heightCm: model.heightCm)
        let lo = min(r, p), hi = max(r, p)
        let pad = (hi - lo) * 0.35
        return (lo - pad)...(hi + pad)
    }

    private var areaBase: Double { chartDomain.lowerBound }

    private var repNumbers: some View {
        let r = model.reps.last
        let first = model.reps.first
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Rep \(r?.index ?? max(1, model.currentRep)) numbers")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                StatTile(label: rangeLabel, value: r.map { model.spec.signal.format($0.extreme) } ?? "…")
                StatTile(label: "Rep time", value: r.map { String(format: "%.1f s", $0.duration) } ?? "…")
                StatTile(label: "Peak speed", value: r.map { Fmt.speed($0.peakSpeed) + " m/s" } ?? "…")
                StatTile(label: "Avg speed", value: r.map { Fmt.speed($0.avgSpeed) + " m/s" } ?? "…")
                if let r, let first, first.index != r.index, first.peakSpeed > 0.05 {
                    StatTile(label: "Peak speed vs rep 1", value: "\(Int(((r.peakSpeed - first.peakSpeed) / first.peakSpeed * 100).rounded()))%")
                }
            }
        }
    }

    private var rangeLabel: String {
        model.spec.peak(heightCm: model.heightCm) > model.spec.rest(heightCm: model.heightCm) ? "Highest" : "Deepest"
    }

    private var checksList: some View {
        let live = model.snapshot.liveChecks
        return VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Rep \(max(1, model.currentRep)) checks", trailing: "scored")
            ForEach(model.spec.checks) { c in
                HStack(spacing: 8) {
                    let r = live[c.id]
                    Rectangle().fill(r == nil ? Theme.chip : (r!.passed ? Theme.tint(c.tint) : Theme.pink)).frame(width: 11, height: 11)
                    Text(c.label).font(.system(size: 14, weight: .medium)).foregroundStyle(r == nil ? Theme.textDim : .white)
                    Spacer()
                    Text(r.map { c.metric.format($0.value) } ?? "waiting")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(r == nil ? Theme.textDim : Theme.tint(c.tint))
                }
                .frame(minHeight: 22)
            }
        }
    }

    private var cueBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: model.voice.isSpeaking ? "waveform" : (model.cueIsGood ? "checkmark" : "exclamationmark.triangle.fill"))
                .symbolEffect(.variableColor.iterative, isActive: model.voice.isSpeaking)
            Text(model.voice.isSpeaking && !model.voice.caption.isEmpty ? model.voice.caption : (model.cue.isEmpty ? "Coach is watching" : model.cue))
                .font(.system(size: 16, weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 12).frame(minHeight: 46)
        .background(Rectangle().fill(model.cueIsGood ? Theme.lime : Theme.amber))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.system(size: 44)).foregroundStyle(Theme.lime)
            Text("Camera access needed").font(.display(30)).foregroundStyle(.white)
            Text("Mixology watches your movement on-device to coach you. Video never leaves your phone.")
                .font(.system(size: 16)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
            PrimaryButton(title: "Open Settings", symbol: "gear") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Close") { dismiss() }.foregroundStyle(Theme.textDim).frame(minHeight: 44)
        }
        .padding(24)
    }
}
