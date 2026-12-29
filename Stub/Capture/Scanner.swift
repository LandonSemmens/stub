import CoreML
import CoreImage
import PDFKit
import UIKit
import Vision

/// A receipt file ready to save, with what was read off it.
struct Scan: Sendable {
    var data: Data
    var ext: String
    var facts: ReceiptFacts
    /// The whole picture before cropping, turned upright, so a wrong crop can be fixed.
    var original: Data?
}

/// Crops, straightens, turns upright and reads receipts, all on the phone.
/// Slow work: call it off the main thread.
enum Scanner {
    private static let context = CIContext()
    static let blackAndWhiteKey = "scan.bw"

    static func canRead(_ name: String) -> Bool {
        ["jpg", "jpeg", "png", "heic", "heif", "webp", "pdf"].contains((name as NSString).pathExtension.lowercased())
    }

    /// A photo: cut out the receipt, turn it upright, read it.
    static func scan(photo data: Data) -> Scan? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let flat = corners(in: image).map { flatten(image, $0) } ?? image
        guard let up = upright(shrink(flat, to: 2200)), let jpeg = jpeg(up.image) else { return nil }
        let whole = render(shrink(image, to: 3000).oriented(turn(up.turns)))
        return Scan(data: jpeg, ext: "jpg", facts: up.facts, original: whole.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.8) })
    }

    /// A file from Photos, Files or the Inbox folder. PDFs and screenshots are kept as they came.
    static func scan(file data: Data, name: String) -> Scan? {
        if name.lowercased().hasSuffix(".pdf") {
            guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
            let box = page.bounds(for: .mediaBox)
            let scale = 2000 / max(box.width, box.height, 1)
            let picture = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox)
            guard let cg = picture.cgImage else { return nil }
            return Scan(data: data, ext: "pdf", facts: facts(recognize(cg)))
        }
        let isScreenshot = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        guard isScreenshot else { return scan(photo: data) }
        guard let image = CIImage(data: data), let cg = render(shrink(image, to: 2200)), let jpeg = jpeg(cg) else { return nil }
        return Scan(data: jpeg, ext: "jpg", facts: facts(recognize(cg)))
    }

    /// The crop someone set by hand. Corners run 0 to 1 from the top left: top left, top right, bottom right, bottom left.
    static func scan(_ image: CGImage, corners: [CGPoint]) -> Scan? {
        let whole = CIImage(cgImage: image)
        let quad = corners.map { CGPoint(x: $0.x, y: 1 - $0.y) }
        guard let cg = render(shrink(flatten(whole, quad), to: 2200)), let jpeg = jpeg(cg) else { return nil }
        return Scan(data: jpeg, ext: "jpg", facts: facts(recognize(cg)))
    }

    /// Where the receipt is in a picture, in the same order and direction as above.
    static func findCorners(_ image: CGImage) -> [CGPoint]? {
        corners(in: CIImage(cgImage: image))?.map { CGPoint(x: $0.x, y: 1 - $0.y) }
    }

    // MARK: Crop

    private static func corners(in image: CIImage) -> [CGPoint]? {
        let request = VNDetectDocumentSegmentationRequest()
        #if targetEnvironment(simulator)
        if let cpu = (try? request.supportedComputeStageDevices)?[.main]?.first(where: { if case .cpu = $0 { true } else { false } }) {
            request.setComputeDevice(cpu, for: .main)
        }
        #endif
        var found: VNRectangleObservation?
        do {
            try VNImageRequestHandler(ciImage: image).perform([request])
            found = request.results?.first
            #if DEBUG
            NSLog("Stub edges: document finder, confidence \(found?.confidence ?? 0)")
            #endif
        } catch {
            // The document finder needs hardware some devices don't have. This one only looks for four straight edges.
            let plain = VNDetectRectanglesRequest()
            plain.minimumAspectRatio = 0.15
            plain.minimumSize = 0.25
            plain.quadratureTolerance = 20
            plain.minimumConfidence = 0.8
            try? VNImageRequestHandler(ciImage: image).perform([plain])
            found = plain.results?.first
            #if DEBUG
            NSLog("Stub edges: four edge finder, confidence \(found?.confidence ?? 0), because \(error.localizedDescription)")
            #endif
        }
        guard let r = found, r.confidence > 0.7, r.boundingBox.width * r.boundingBox.height > 0.08 else { return nil }
        return [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]
    }

    private static func flatten(_ image: CIImage, _ c: [CGPoint]) -> CIImage {
        let e = image.extent
        func point(_ p: CGPoint) -> CIVector { CIVector(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }
        return image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": point(c[0]), "inputTopRight": point(c[1]),
            "inputBottomRight": point(c[2]), "inputBottomLeft": point(c[3]),
        ])
    }

    // MARK: Turn upright

    private static func turn(_ quarters: Int) -> CGImagePropertyOrientation { [.up, .right, .down, .left][quarters % 4] }

    /// Reads the text to learn which way is up. A picture that's already upright is read only once.
    private static func upright(_ image: CIImage) -> (image: CGImage, turns: Int, facts: ReceiptFacts)? {
        var best: (score: Double, image: CGImage, turns: Int, text: [VNRecognizedTextObservation])?
        var order = [0, 1, 3, 2]
        while !order.isEmpty {
            let turns = order.removeFirst()
            guard let cg = render(image.oriented(turn(turns))) else { continue }
            let text = recognize(cg)
            let lean = quartersOff(text, width: cg.width, height: cg.height)
            let s = lean == 0 ? score(text) : 0
            if best == nil || s > best!.score { best = (s, cg, turns, text) }
            if s >= 60 { break }
            // The text itself says which way to turn, so try that next.
            if lean != 0, let i = order.firstIndex(of: (turns + lean) % 4) { order.insert(order.remove(at: i), at: 0) }
        }
        return best.map { ($0.image, $0.turns, facts($0.text)) }
    }

    /// Clockwise quarter turns that would put most of the text upright.
    private static func quartersOff(_ text: [VNRecognizedTextObservation], width: Int, height: Int) -> Int {
        var votes = [0.0, 0.0, 0.0, 0.0]
        for o in text {
            let n = o.topCandidates(1).first?.string.count ?? 0
            guard n >= 3 else { continue }
            let dx = (o.topRight.x - o.topLeft.x) * Double(width), dy = (o.topRight.y - o.topLeft.y) * Double(height)
            let k = abs(dx) >= abs(dy) ? (dx >= 0 ? 0 : 2) : (dy > 0 ? 1 : 3)
            votes[k] += Double(n)
        }
        return votes.firstIndex(of: votes.max() ?? 0) ?? 0
    }

    /// High when it reads like a receipt: prices and the words every receipt has.
    private static func score(_ text: [VNRecognizedTextObservation]) -> Double {
        let known = ["total", "tax", "cash", "change", "visa", "store", "receipt", "date", "amount", "thank", "card", "order"]
        return text.reduce(0) { sum, o in
            guard let c = o.topCandidates(1).first else { return sum }
            let s = c.string.lowercased()
            let price = ReceiptReader.amounts(s).isEmpty ? 0.0 : 15
            return sum + price + (known.contains { s.contains($0) } ? 20 : 0) + Double(c.confidence) * Double(min(s.count, 20)) * 0.1
        }
    }

    // MARK: Pictures and text

    private static func shrink(_ image: CIImage, to longest: CGFloat) -> CIImage {
        let scale = min(1, longest / max(image.extent.width, image.extent.height, 1))
        return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    private static func render(_ image: CIImage) -> CGImage? {
        image.extent.isEmpty ? nil : context.createCGImage(image, from: image.extent.integral)
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        guard UserDefaults.standard.bool(forKey: blackAndWhiteKey) else { return UIImage(cgImage: image).jpegData(compressionQuality: 0.65) }
        let grey = CIImage(cgImage: image).applyingFilter("CIColorControls", parameters: ["inputSaturation": 0, "inputContrast": 1.2])
        return render(grey).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.6) }
    }

    private static func recognize(_ image: CGImage) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false // It "fixes" prices and store names.
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results ?? []
    }

    private static func facts(_ text: [VNRecognizedTextObservation]) -> ReceiptFacts {
        ReceiptReader.read(text.compactMap { o in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return ReadText(text: s, x: b.minX, y: 1 - b.maxY, w: b.width, h: b.height)
        })
    }
}
