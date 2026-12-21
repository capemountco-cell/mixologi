import AVFoundation
import UIKit

/// Back-camera stills for Bar Scan, tuned for speed: tap for one shot, hold to fire a rapid burst.
/// Every photo is downscaled and JPEG-compressed off the main thread before it is handed back.
final class BurstCamera: NSObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "mixology.barscan.camera")
    private let encodeQueue = DispatchQueue(label: "mixology.barscan.encode", qos: .userInitiated)
    private var configured = false
    private var inFlight = 0
    private var device: AVCaptureDevice?

    /// Called on the main thread with each processed photo (JPEG, long edge `maxEdge`).
    var onPhoto: (@MainActor (Data) -> Void)?
    var maxEdge: CGFloat = 1024

    func configure() {
        queue.async { [self] in
            guard !configured else { return }
            session.beginConfiguration()
            session.sessionPreset = .photo
            guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input),
                  session.canAddOutput(output) else {
                session.commitConfiguration()
                return
            }
            session.addInput(input)
            session.addOutput(output)
            output.maxPhotoQualityPrioritization = .speed
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            device = cam
            if (try? cam.lockForConfiguration()) != nil {
                if cam.isFocusModeSupported(.continuousAutoFocus) { cam.focusMode = .continuousAutoFocus }
                if cam.isExposureModeSupported(.continuousAutoExposure) { cam.exposureMode = .continuousAutoExposure }
                cam.unlockForConfiguration()
            }
            session.commitConfiguration()
            configured = true
        }
    }

    func start() { queue.async { [self] in if !session.isRunning { session.startRunning() } } }
    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    /// Steady light for dark back bars (a flash per shot would slow the burst down).
    func setTorch(_ on: Bool) {
        queue.async { [self] in
            guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
    }

    /// Takes one photo. Skips the shot if too many are still being captured, so a held shutter never backs up.
    func capture() {
        queue.async { [self] in
            guard session.isRunning, inFlight < 3 else { return }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.photoQualityPrioritization = .speed
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            inFlight += 1
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        queue.async { [self] in inFlight = max(0, inFlight - 1) }
        guard error == nil, let data = photo.fileDataRepresentation() else { return }
        let edge = maxEdge
        encodeQueue.async { [weak self] in
            guard let self, let jpeg = Self.shrink(data, maxEdge: edge) else { return }
            let deliver = onPhoto
            Task { @MainActor in deliver?(jpeg) }
        }
    }

    /// Downscales and recompresses a photo so a batch fits comfortably in one request.
    static func shrink(_ data: Data, maxEdge: CGFloat, quality: CGFloat = 0.6) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        return shrink(img, maxEdge: maxEdge, quality: quality)
    }

    static func shrink(_ img: UIImage, maxEdge: CGFloat, quality: CGFloat = 0.6) -> Data? {
        let size = img.size
        let scale = min(1, maxEdge / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: target))
        }
        return out.jpegData(compressionQuality: quality)
    }

    /// An uploaded photo or scanned page, kept sharp enough to read small print but under the server's
    /// per-photo limit (1.5 MB once base64-encoded).
    static func detailed(_ data: Data, maxBytes: Int = 1_100_000) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        for (edge, quality) in [(2048, 0.6), (1600, 0.5), (1280, 0.5), (1024, 0.4)] as [(CGFloat, CGFloat)] {
            if let jpeg = shrink(img, maxEdge: edge, quality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    /// A house-book photo from the asset catalogue, as a small JPEG for the image model's style reference.
    static func reference(_ asset: String) -> Data? {
        guard let img = UIImage(named: asset) else { return nil }
        return shrink(img, maxEdge: 512, quality: 0.75)
    }
}
