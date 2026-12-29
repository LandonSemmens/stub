import CoreImage
import PDFKit
import UIKit
import Vision

/// A receipt file ready to save, with what was read off it.
struct Scan: Sendable {
    var data: Data
    var ext: String
    var facts: ReceiptFacts
}

/// Straightens, shrinks and reads receipts, all on the phone. Slow work: call it off the main thread.
enum Scanner {
    private static let context = CIContext()

    static func canRead(_ name: String) -> Bool {
        ["jpg", "jpeg", "png", "heic", "heif", "webp", "pdf"].contains((name as NSString).pathExtension.lowercased())
    }

    /// A photo from the camera: cut out the receipt, then read it.
    static func scan(photo data: Data) -> Scan? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        return finish(straighten(image) ?? image)
    }

    /// A file from Photos, Files or the Inbox folder. PDFs are kept as they came.
    static func scan(file data: Data, name: String) -> Scan? {
        if name.lowercased().hasSuffix(".pdf") {
            guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
            let box = page.bounds(for: .mediaBox)
            let scale = 2000 / max(box.width, box.height, 1)
            let picture = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox)
            guard let cg = picture.cgImage else { return nil }
            return Scan(data: data, ext: "pdf", facts: read(cg))
        }
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        return finish(image)
    }

    private static func finish(_ image: CIImage) -> Scan? {
        let longest = max(image.extent.width, image.extent.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 2200 / longest)
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = context.createCGImage(small, from: small.extent.integral),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.65) else { return nil }
        return Scan(data: jpeg, ext: "jpg", facts: read(cg))
    }

    private static func straighten(_ image: CIImage) -> CIImage? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(ciImage: image).perform([request])
        guard let r = request.results?.first, r.confidence > 0.7,
              r.boundingBox.width * r.boundingBox.height > 0.08 else { return nil }
        let e = image.extent
        func point(_ p: CGPoint) -> CIVector { CIVector(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }
        return image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": point(r.topLeft), "inputTopRight": point(r.topRight),
            "inputBottomLeft": point(r.bottomLeft), "inputBottomRight": point(r.bottomRight),
        ])
    }

    private static func read(_ image: CGImage) -> ReceiptFacts {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false // It "fixes" prices and store names.
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let pieces = (request.results ?? []).compactMap { o -> ReadText? in
            guard let text = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return ReadText(text: text, x: b.minX, y: 1 - b.maxY, w: b.width, h: b.height)
        }
        return ReceiptReader.read(pieces)
    }
}
