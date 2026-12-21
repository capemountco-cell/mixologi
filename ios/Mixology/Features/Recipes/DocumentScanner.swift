import SwiftUI
import VisionKit

/// Apple's document scanner: finds the page edges, flattens it, and takes as many pages as needed.
struct DocumentScanner: UIViewControllerRepresentable {
    /// The scanned pages, nil if cancelled, or why it failed.
    var onFinish: (Result<VNDocumentCameraScan?, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onFinish: (Result<VNDocumentCameraScan?, Error>) -> Void
        init(_ onFinish: @escaping (Result<VNDocumentCameraScan?, Error>) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ vc: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(.success(scan))
        }

        func documentCameraViewControllerDidCancel(_ vc: VNDocumentCameraViewController) { onFinish(.success(nil)) }

        func documentCameraViewController(_ vc: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(.failure(error))
        }
    }
}
