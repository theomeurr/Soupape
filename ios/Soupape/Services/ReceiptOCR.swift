import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Plusieurs lectures du même ticket par Vision, sur l'appareil. On s'arrête dès que tout est lu et recoupé.
enum ReceiptOCR {
    private static let context = CIContext()

    static func read(_ images: [CIImage]) async throws -> Receipt {
        var readings: [ReceiptReading] = []
        var receipt = Receipt()
        for step in 0..<3 {
            for image in images {
                try Task.checkCancellation()
                guard let prepared = try await prepare(image, step: step),
                      let cg = context.createCGImage(prepared, from: prepared.extent) else { continue }
                readings += try await recognize(cg)
            }
            receipt = ReceiptParser.parse(readings)
            if receipt.isComplete { break }
        }
        return receipt
    }

    /// 0 : photo telle quelle. 1 : ticket détouré et redressé, encre renforcée. 2 : photo entière, encre renforcée.
    private static func prepare(_ image: CIImage, step: Int) async throws -> CIImage? {
        switch step {
        case 0: return resized(image, minSide: 0)
        case 1: return try await cropped(image).map { strengthened(resized($0, minSide: 1400)) }
        default: return strengthened(resized(image, minSide: 1400))
        }
    }

    /// Trop grande, l'image ralentit la lecture ; trop petite, les virgules disparaissent.
    private static func resized(_ image: CIImage, minSide: CGFloat) -> CIImage {
        let size = image.extent.size
        let k = max(size.width, size.height) > 4000 ? 4000 / max(size.width, size.height)
            : min(size.width, size.height) < minSide ? min(2.5, minSide / min(size.width, size.height)) : 1
        guard k != 1 else { return image }
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(k)
        return f.outputImage.map { $0.transformed(by: .init(translationX: -$0.extent.minX, y: -$0.extent.minY)) } ?? image
    }

    /// Divise l'image par son fond flouté : efface ombres et papier jauni, puis fonce l'encre pâle.
    private static func strengthened(_ image: CIImage) -> CIImage {
        let gray = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        let radius = min(image.extent.width, image.extent.height) / 25
        let background = gray.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: image.extent)
        // Le mode « divide » de Core Image calcule fond ÷ image d'entrée.
        let flat = background.applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: gray])
        return flat.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.9, kCIInputBrightnessKey: -0.28]).cropped(to: image.extent)
    }

    private static func cropped(_ image: CIImage) async throws -> CIImage? {
        guard let cg = context.createCGImage(image, from: image.extent),
              let page = try await DetectDocumentSegmentationRequest().perform(on: cg), page.confidence > 0.7 else { return nil }
        let size = image.extent.size
        func point(_ p: NormalizedPoint) -> CGPoint { CGPoint(x: p.x * size.width + image.extent.minX, y: p.y * size.height + image.extent.minY) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = image
        (f.topLeft, f.topRight, f.bottomLeft, f.bottomRight) = (point(page.topLeft), point(page.topRight), point(page.bottomLeft), point(page.bottomRight))
        guard let out = f.outputImage, out.extent.width * out.extent.height > size.width * size.height * 0.08 else { return nil }
        return out.transformed(by: .init(translationX: -out.extent.minX, y: -out.extent.minY))
    }

    /// Une lecture par rang d'hypothèse : la virgule ou le chiffre juste est souvent le deuxième choix de Vision.
    private static func recognize(_ image: CGImage) async throws -> [ReceiptReading] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "fr-FR")]
        let found = try await request.perform(on: image)
        let (w, h) = (Double(image.width), Double(image.height))
        func point(_ p: NormalizedPoint) -> SIMD2<Double> { [p.x * w, (1 - p.y) * h] }

        // Sens moyen de l'écriture : un ticket penché, ou même couché, garde ses lignes entières.
        let sum = found.reduce(SIMD2<Double>.zero) { $0 + point($1.topRight) - point($1.topLeft) }
        let length = (sum * sum).sum().squareRoot()
        let along: SIMD2<Double> = length > 0 ? sum / length : [1, 0]
        let down: SIMD2<Double> = [-along.y, along.x]

        return (0..<3).map { rank in
            let fragments = found.compactMap { o -> TextFragment? in
                let texts = o.topCandidates(3)
                guard let text = (rank < texts.count ? texts[rank] : texts.first)?.string else { return nil }
                let left = (point(o.topLeft) + point(o.bottomLeft)) / 2, right = (point(o.topRight) + point(o.bottomRight)) / 2
                let side = point(o.bottomLeft) - point(o.topLeft)
                return TextFragment(text: text, x: (left * along).sum(), y: ((left + right) / 2 * down).sum(), height: (side * side).sum().squareRoot())
            }
            return ReceiptReading(rows: ReceiptParser.rows(fragments), weight: 1 / Double(rank + 1))
        }
    }
}
