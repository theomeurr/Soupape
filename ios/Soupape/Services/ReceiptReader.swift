import SwiftUI
import VisionKit

/// Lecture du ticket, entièrement sur l'appareil. Plusieurs photos du même ticket se complètent.
enum ReceiptReader {
    static func read(_ images: [UIImage]) async throws -> Receipt {
        try await ReceiptOCR.read(images.compactMap { image in
            image.cgImage.map { CIImage(cgImage: $0).oriented(CGImagePropertyOrientation(image.imageOrientation)) }
                .map { $0.transformed(by: .init(translationX: -$0.extent.minX, y: -$0.extent.minY)) }
        })
    }
}

private extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        self = switch o {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// Appareil photo « document » d'iOS : cadre, redresse et nettoie la page.
struct DocumentCamera: UIViewControllerRepresentable {
    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }
    var onFinish: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let c = VNDocumentCameraViewController()
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        init(_ onFinish: @escaping ([UIImage]) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map(scan.imageOfPage))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onFinish([]) }
    }
}
