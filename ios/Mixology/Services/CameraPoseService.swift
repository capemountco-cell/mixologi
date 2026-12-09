import Foundation
import AVFoundation
import Vision
import CoreGraphics

/// Runs the camera and Apple Vision body-pose detection fully on device, frame by frame.
/// The front camera is mirrored (like a mirror), and frames are delivered upright in portrait.
final class CameraPoseService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "mixology.camera.session")
    private let visionQueue = DispatchQueue(label: "mixology.camera.vision", qos: .userInteractive)
    private let request = VNDetectHumanBodyPoseRequest()
    private let handRequest: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    /// Hand tracking costs extra time per frame; only on when the technique needs it.
    var tracksHands = true
    private var input: AVCaptureDeviceInput?
    private(set) var position: AVCaptureDevice.Position = .front

    /// Called on the main thread with each detected body pose (nil when nobody is visible) and hands.
    var onPose: ((Pose?, [HandPose]) -> Void)?
    /// Frames per second actually analysed.
    private(set) var fps: Double = 0
    private var lastFrame = CFAbsoluteTimeGetCurrent()

    static var authorized: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    var isMirrored: Bool { position == .front }

    func configure(position: AVCaptureDevice.Position = .front) {
        sessionQueue.async { [self] in
            self.position = position
            session.beginConfiguration()
            session.sessionPreset = .hd1280x720
            if let input { session.removeInput(input) }
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                  let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) else {
                session.commitConfiguration()
                return
            }
            session.addInput(newInput)
            input = newInput
            if !session.outputs.contains(output), session.canAddOutput(output) {
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                output.setSampleBufferDelegate(self, queue: visionQueue)
                session.addOutput(output)
            }
            if let c = output.connection(with: .video) {
                if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = position == .front
                }
            }
            try? device.lockForConfiguration()
            if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 }) {
                device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            }
            device.unlockForConfiguration()
            session.commitConfiguration()
        }
    }

    func start() { sessionQueue.async { [self] in if !session.isRunning { session.startRunning() } } }
    func stop() { sessionQueue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func flip() { configure(position: position == .front ? .back : .front) }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = CGFloat(CVPixelBufferGetWidth(pixel)), h = CGFloat(CVPixelBufferGetHeight(pixel))
        let handler = VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up)
        var pose: Pose?
        var hands: [HandPose] = []
        let aspect = w / max(h, 1)
        do {
            try handler.perform(tracksHands ? [request, handRequest] : [request])
            if let obs = request.results?.max(by: { $0.confidence < $1.confidence }) {
                pose = Self.makePose(obs, aspect: aspect)
            }
            if tracksHands { hands = (handRequest.results ?? []).compactMap { Self.makeHand($0, aspect: aspect) } }
        } catch {
            pose = nil
        }
        let now = CFAbsoluteTimeGetCurrent()
        fps = fps * 0.9 + (1 / max(0.001, now - lastFrame)) * 0.1
        lastFrame = now
        DispatchQueue.main.async { [weak self] in self?.onPose?(pose, hands) }
    }

    private static let map: [VNHumanBodyPoseObservation.JointName: Joint] = [
        .nose: .nose, .leftEar: .leftEar, .rightEar: .rightEar, .neck: .neck,
        .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder, .leftElbow: .leftElbow, .rightElbow: .rightElbow,
        .leftWrist: .leftWrist, .rightWrist: .rightWrist, .leftHip: .leftHip, .rightHip: .rightHip,
    ]

    private static let handMap: [VNHumanHandPoseObservation.JointName: HandJoint] = [
        .wrist: .wrist, .thumbTip: .thumbTip, .indexMCP: .indexMCP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middleTip: .middleTip, .littleMCP: .littleMCP,
    ]

    static func makeHand(_ obs: VNHumanHandPoseObservation, aspect: CGFloat) -> HandPose? {
        guard let all = try? obs.recognizedPoints(.all) else { return nil }
        var pts: [HandJoint: CGPoint] = [:]
        for (name, p) in all {
            guard let j = handMap[name], p.confidence > 0.3 else { continue }
            pts[j] = CGPoint(x: p.location.x, y: 1 - p.location.y)
        }
        guard pts[.wrist] != nil, pts.count >= 3 else { return nil }
        return HandPose(points: pts, aspect: aspect)
    }

    static func makePose(_ obs: VNHumanBodyPoseObservation, aspect: CGFloat) -> Pose? {
        guard let all = try? obs.recognizedPoints(.all) else { return nil }
        var pts: [Joint: CGPoint] = [:]
        var conf: [Joint: Float] = [:]
        for (name, p) in all {
            guard let j = map[name], p.confidence > 0.1 else { continue }
            // Vision is bottom-left origin; flip to top-left.
            pts[j] = CGPoint(x: p.location.x, y: 1 - p.location.y)
            conf[j] = p.confidence
        }
        guard pts.count >= 3 else { return nil }
        return Pose(points: pts, confidence: conf, aspect: aspect)
    }
}
