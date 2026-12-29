import AVFoundation
import SwiftUI
import Vision

/// The rear camera, set up for paper: it looks for a receipt and takes one photo at a time.
@MainActor @Observable
final class Camera {
    enum Access { case unknown, allowed, denied, missing }

    private(set) var access: Access = .unknown
    private(set) var hasLight = false
    private(set) var progress = 0.0
    var light = false { didSet { worker.setLight(light) } }
    @ObservationIgnored let worker = CameraWorker()

    func start() async {
        #if targetEnvironment(simulator)
        access = .missing
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: access = .allowed
        case .notDetermined: access = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        default: access = .denied
        }
        guard access == .allowed else { return }
        guard await worker.start() else { access = .missing; return }
        hasLight = worker.hasLight
        worker.onProgress = { [weak self] p in
            guard let self, self.progress != p else { return }
            self.progress = p
        }
        #endif
    }

    func stop() {
        light = false
        progress = 0
        worker.stop()
    }
}

/// Talks to the camera on its own queue.
final class CameraWorker: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    /// Corners of a receipt in view, 0 to 1 from the top left of the upright picture. Called on the main thread.
    var onCorners: (([CGPoint]?) -> Void)?
    /// Called on the main thread once a receipt has held still for about a second. Fires again only after the paper leaves the view.
    var onSteady: (() -> Void)?
    /// How close it is to firing, 0 to 1.
    var onProgress: ((Double) -> Void)?
    static let autoKey = "auto.shutter"
    private var last: [CGPoint] = []
    private var still = 0, empty = 0, armed = true
    private(set) var hasLight = false

    private let queue = DispatchQueue(label: "stub.camera")
    private let frames = DispatchQueue(label: "stub.camera.frames")
    private let photo = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var waiting: CheckedContinuation<Data?, Never>?
    private var lastLook = Date.distantPast

    func start() async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                if device == nil { setUp() }
                if device != nil, !session.isRunning { session.startRunning() }
                done.resume(returning: device != nil)
            }
        }
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    private func setUp() {
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera],
            mediaType: .video, position: .back).devices.first
        guard let camera = found, let input = try? AVCaptureDeviceInput(device: camera) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(photo) else { return }
        session.addInput(input)
        session.addOutput(photo)
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: frames)
        if session.canAddOutput(video) { session.addOutput(video) }
        for output in [photo, video] as [AVCaptureOutput] {
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
        if (try? camera.lockForConfiguration()) != nil {
            // On phones whose widest lens comes first, this is the normal 1x view. The phone still
            // switches to the close-up lens by itself when the paper is near.
            if camera.deviceTypeIsWideFirst, let first = camera.virtualDeviceSwitchOverVideoZoomFactors.first {
                camera.videoZoomFactor = CGFloat(truncating: first)
            }
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            camera.unlockForConfiguration()
        }
        hasLight = camera.hasTorch
        device = camera
    }

    func setLight(_ on: Bool) {
        queue.async { [self] in
            guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
    }

    func takePhoto() async -> Data? {
        // However it was taken, the same paper shouldn't be taken again by itself.
        frames.async { [self] in armed = false; still = 0; empty = 0 }
        return await withCheckedContinuation { done in
            queue.async { [self] in
                guard session.isRunning, waiting == nil else { return done.resume(returning: nil) }
                waiting = done
                let settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = .balanced
                photo.capturePhoto(with: settings, delegate: self)
            }
        }
    }
}

private extension AVCaptureDevice {
    var deviceTypeIsWideFirst: Bool { deviceType == .builtInTripleCamera || deviceType == .builtInDualWideCamera }
}

extension CameraWorker: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in
            waiting?.resume(returning: data)
            waiting = nil
        }
    }
}

extension CameraWorker: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard Date.now.timeIntervalSince(lastLook) > 0.15, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastLook = .now
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
        var corners: [CGPoint]?
        if let r = request.results?.first, r.confidence > 0.7, r.boundingBox.width * r.boundingBox.height > 0.08 {
            corners = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
        }
        let steady = isSteady(corners)
        let progress = armed ? min(1, Double(still) / 6) : 0
        DispatchQueue.main.async { [self] in
            guard session.isRunning else { return }
            onCorners?(corners)
            onProgress?(progress)
            if steady { onSteady?() }
        }
    }

    private func isSteady(_ corners: [CGPoint]?) -> Bool {
        guard UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true else { still = 0; return false }
        guard let corners else {
            empty += 1
            still = 0
            if empty >= 4 { armed = true }
            return false
        }
        empty = 0
        let moved = last.count == 4 ? zip(corners, last).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1 : 1
        last = corners
        still = moved < 0.012 ? still + 1 : 0
        guard armed, still >= 6 else { return false }
        armed = false
        still = 0
        return true
    }
}

/// The live picture, with a blue outline around the receipt.
struct CameraPreview: UIViewRepresentable {
    let worker: CameraWorker

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.preview.session = worker.session
        v.preview.videoGravity = .resizeAspectFill
        worker.onCorners = { [weak v] in v?.show($0) }
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private let outline = CAShapeLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            outline.strokeColor = UIColor(Theme.blue).cgColor
            outline.fillColor = UIColor(Theme.blue).withAlphaComponent(0.12).cgColor
            outline.lineWidth = 3
            outline.lineJoin = .round
            outline.opacity = 0
            layer.addSublayer(outline)
        }

        required init?(coder: NSCoder) { fatalError("Not used") }

        func show(_ corners: [CGPoint]?) {
            guard let corners, corners.count == 4 else { outline.opacity = 0; return }
            // The preview layer wants points in the sensor's own sideways direction.
            let points = corners.map { preview.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: $0.y, y: 1 - $0.x)) }
            let path = UIBezierPath()
            path.move(to: points[0])
            points.dropFirst().forEach { path.addLine(to: $0) }
            path.close()
            if outline.opacity > 0, !UIAccessibility.isReduceMotionEnabled {
                let move = CABasicAnimation(keyPath: "path")
                move.fromValue = outline.presentation()?.path ?? outline.path
                move.duration = 0.15
                outline.add(move, forKey: "path")
            }
            outline.path = path.cgPath
            outline.opacity = 1
        }
    }
}
