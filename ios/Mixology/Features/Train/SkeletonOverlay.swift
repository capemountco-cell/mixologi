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

/// Skeleton, joint markers, numbered metric badges, midfoot line and bar path, drawn over the video.
struct SkeletonOverlay: View {
    var pose: Pose?
    var spec: ExerciseSpec
    var trail: [CGPoint]
    var failing: Set<Metric>

    var body: some View {
        GeometryReader { geo in
            if let pose {
                let mapper = FrameMapper(viewSize: geo.size, frameAspect: pose.aspect)
                let s = pose.dominantSide
                let pt: (Joint) -> CGPoint? = { j in pose.has(j) ? pose.points[j].map(mapper.map) : nil }
                ZStack {
                    Canvas { ctx, _ in
                        // Midfoot plumb line.
                        if let an = pt(.ankle(s)) {
                            var line = Path()
                            line.move(to: CGPoint(x: an.x, y: an.y + 10))
                            line.addLine(to: CGPoint(x: an.x, y: max(0, an.y - geo.size.height * 0.75)))
                            ctx.stroke(line, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 7]))
                        }
                        // Bar path.
                        for (i, p) in trail.enumerated() {
                            let m = mapper.map(p)
                            let a = Double(i + 1) / Double(max(1, trail.count))
                            ctx.fill(Path(ellipseIn: CGRect(x: m.x - 4, y: m.y - 4, width: 8, height: 8)), with: .color(.white.opacity(0.25 + 0.5 * a)))
                        }
                        // Opposite limbs, faint.
                        let o: BodySide = s == .left ? .right : .left
                        let faint: [Joint] = [.shoulder(o), .elbow(o), .wrist(o)]
                        let faintLegs: [Joint] = [.hip(o), .knee(o), .ankle(o)]
                        for chain in [faint, faintLegs] { stroke(ctx, chain.compactMap(pt), color: .white.opacity(0.35), width: 3) }
                        // Main chain, wrist to ankle, lime.
                        let chain: [Joint] = [.wrist(s), .elbow(s), .shoulder(s), .hip(s), .knee(s), .ankle(s)]
                        stroke(ctx, chain.compactMap(pt), color: Theme.lime, width: 5)
                        if let ear = pt(.ear(s)) ?? pt(.nose), let sh = pt(.shoulder(s)) {
                            stroke(ctx, [ear, sh], color: Theme.lime.opacity(0.6), width: 3)
                        }
                        for j in chain {
                            guard let p = pt(j) else { continue }
                            let r: CGFloat = 8
                            let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                            ctx.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.55)))
                            ctx.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 2.5)
                        }
                    }
                    // Numbered badges with a leader line.
                    ForEach(Array(badges(s: s, pt: pt).enumerated()), id: \.offset) { _, b in
                        Path { p in p.move(to: b.at); p.addLine(to: CGPoint(x: b.at.x + 44, y: b.at.y)) }
                            .stroke(b.bad ? Theme.pink : Theme.lime, lineWidth: 2)
                        NumberBadge(n: b.n, size: 26)
                            .overlay(Circle().stroke(b.bad ? Theme.pink : .clear, lineWidth: 3))
                            .position(x: b.at.x + 56, y: b.at.y)
                    }
                    if let an = pt(.ankle(s)) {
                        Text("midfoot").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .shadow(radius: 2).position(x: an.x + 34, y: an.y - 14)
                    }
                }
                .animation(nil, value: pose.timestamp)
            }
        }
        .allowsHitTesting(false)
    }

    private func stroke(_ ctx: GraphicsContext, _ pts: [CGPoint], color: Color, width: CGFloat) {
        guard pts.count > 1 else { return }
        var path = Path()
        path.move(to: pts[0])
        for p in pts.dropFirst() { path.addLine(to: p) }
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private struct Badge { var n: Int; var at: CGPoint; var bad: Bool }

    private func badges(s: BodySide, pt: (Joint) -> CGPoint?) -> [Badge] {
        var out: [Badge] = []
        var n = 0
        for m in spec.live {
            guard let a = m.anchor else { continue }
            n += 1
            let p: CGPoint? = {
                switch a {
                case .elbow: return pt(.elbow(s))
                case .wrist: return pt(.wrist(s))
                case .shoulder: return pt(.shoulder(s))
                case .hip: return pt(.hip(s))
                case .knee: return pt(.knee(s))
                case .torso:
                    guard let sh = pt(.shoulder(s)), let hp = pt(.hip(s)) else { return nil }
                    return Geometry.mid(sh, hp)
                }
            }()
            if let p { out.append(Badge(n: n, at: p, bad: failing.contains(m.metric))) }
        }
        return out
    }
}
