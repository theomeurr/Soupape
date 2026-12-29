import SwiftUI
import Vision
import VisionKit

/// Lecture du ticket par Vision, entièrement sur l'appareil.
enum ReceiptReader {
    static func read(_ image: UIImage) async throws -> Receipt {
        guard let data = image.jpegData(compressionQuality: 0.95) else { return Receipt() }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "fr-FR")]
        let fragments = try await request.perform(on: data).compactMap { o -> TextFragment? in
            guard let text = o.topCandidates(1).first?.string else { return nil }
            let box = o.boundingBox.cgRect
            return TextFragment(text: text, x: box.minX, y: 1 - box.midY, height: box.height)
        }
        return ReceiptParser.parse(ReceiptParser.rows(fragments))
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
