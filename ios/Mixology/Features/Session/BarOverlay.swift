import SwiftUI
import AVFoundation

/// Live camera preview (mirrored for the front camera).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = previewLayer.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) { uiView.setNeedsLayout() }
}

/// Maps normalized frame coordinates onto an aspect-filled view.
struct FrameMapper {
    var viewSize: CGSize
    var frameAspect: CGFloat // width / height

    func map(_ p: CGPoint) -> CGPoint {
        let fw = frameAspect, fh: CGFloat = 1
        let scale = max(viewSize.width / fw, viewSize.height / fh)
        let dw = fw * scale, dh = fh * scale
        let ox = (viewSize.width - dw) / 2, oy = (viewSize.height - dh) / 2
        return CGPoint(x: p.x * dw + ox, y: p.y * dh + oy)
    }
}

/// Upper body, working hand, motion trail and (for pours) the bottle tilt gauge, drawn over the video.
struct BarOverlay: View {
    var pose: Pose?
    var hand: HandPose?
    var kind: TechniqueKind?
    var workingOnScreenRight: Bool
    var trail: [CGPoint]
    var tilt: Double?
    var failing: Bool

    var body: some View {
        GeometryReader { geo in
            let aspect = pose?.aspect ?? hand?.aspect ?? 9.0 / 16.0
            let mapper = FrameMapper(viewSize: geo.size, frameAspect: aspect)
            Canvas { ctx, _ in
                // Motion trail of the tin, spoon tip or bottle hand.
                for (i, p) in trail.enumerated() {
                    let m = mapper.map(p)
                    let a = Double(i + 1) / Double(max(1, trail.count))
                    let r = 2.5 + 3.5 * a
                    ctx.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)),
                             with: .color(Theme.cyan.opacity(0.2 + 0.6 * a)))
                }
                if let pose {
                    let pt: (Joint) -> CGPoint? = { j in pose.has(j) ? pose.points[j].map(mapper.map) : nil }
                    let work = pose.arm(onScreenRight: workingOnScreenRight)
                    let other = pose.arm(onScreenRight: !workingOnScreenRight)
                    stroke(ctx, [other.wrist, other.elbow, other.shoulder].compactMap(pt), color: .white.opacity(0.45), width: 3)
                    if let l = pt(.leftShoulder), let r = pt(.rightShoulder) {
                        stroke(ctx, [l, r], color: .white.opacity(0.6), width: 3)
                        if let n = pt(.nose) ?? pt(.neck) {
                            let mid = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
                            stroke(ctx, [mid, n], color: .white.opacity(0.35), width: 2)
                        }
                    }
                    let main = failing ? Theme.pink : Theme.lime
                    stroke(ctx, [work.shoulder, work.elbow, work.wrist].compactMap(pt), color: main, width: 5)
                    for j in [work.shoulder, work.elbow, work.wrist, other.wrist] {
                        guard let c = pt(j) else { continue }
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12)), with: .color(.white))
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7)), with: .color(main))
                    }
                }
                if let hand {
                    let hp: (HandJoint) -> CGPoint? = { j in hand.points[j].map(mapper.map) }
                    let fingers: [[HandJoint]] = [[.wrist, .indexMCP, .indexTip], [.wrist, .middleMCP, .middleTip], [.wrist, .littleMCP], [.wrist, .thumbTip]]
                    for f in fingers { stroke(ctx, f.compactMap(hp), color: Theme.lavender, width: 2.5) }
                    for j in HandJoint.allCases {
                        guard let c = hp(j) else { continue }
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(Theme.lavender))
                    }
                }
            }
            if kind == .pour, let tilt, let anchor = gaugeAnchor(mapper) {
                TiltGauge(tilt: tilt)
                    .frame(width: 92, height: 92)
                    .position(x: min(max(anchor.x, 56), geo.size.width - 56), y: min(max(anchor.y - 80, 120), geo.size.height - 200))
                    .allowsHitTesting(false)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func gaugeAnchor(_ mapper: FrameMapper) -> CGPoint? {
        if let w = hand?.points[.wrist] { return mapper.map(w) }
        if let pose, let w = pose.points[pose.arm(onScreenRight: workingOnScreenRight).wrist] { return mapper.map(w) }
        return nil
    }

    private func stroke(_ ctx: GraphicsContext, _ pts: [CGPoint], color: Color, width: CGFloat) {
        guard pts.count > 1 else { return }
        var p = Path()
        p.move(to: pts[0])
        for q in pts.dropFirst() { p.addLine(to: q) }
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

/// Half-dial showing bottle tilt with the tip and full-pour marks.
struct TiltGauge: View {
    var tilt: Double

    var body: some View {
        ZStack {
            Circle().trim(from: 0.5, to: 1).stroke(Theme.chip, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            Circle().trim(from: 0.5, to: 0.5 + 0.5 * min(1, max(0.005, tilt / 180)))
                .stroke(tilt >= 50 ? Theme.lime : Theme.cyan, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            VStack(spacing: -2) {
                Text("\(Int(tilt.rounded()))°").font(.displayBold(24)).foregroundStyle(.white).monospacedDigit()
                Text(tilt >= 50 ? "pouring" : tilt >= 20 ? "tipping" : "level").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textDim)
            }
            .offset(y: 4)
        }
        .padding(6)
        .background(Circle().fill(Theme.panel.opacity(0.75)))
    }
}
