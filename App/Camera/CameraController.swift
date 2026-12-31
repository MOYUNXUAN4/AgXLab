import AVFoundation
import CoreVideo
import Foundation
import UIKit

/// Manages real-time 60 FPS camera streaming to Metal and high-latitude ProRAW DNG / HEIF still capture.
final class CameraController: NSObject, ObservableObject {
    @Published var isAuthorized = false
    @Published var permissionDenied = false
    @Published var supportsProRAW = false
    @Published var useProRAW = false
    @Published var zoomFactor: CGFloat = 1.0
    @Published var availableZoomStops: [CGFloat] = [1.0, 2.0]
    @Published var isCapturing = false
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var focusIndicatorPoint: CGPoint?
    @Published var isSimulator: Bool = {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }()

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.moyunxuan.agxlab.camera.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.moyunxuan.agxlab.camera.video", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private var currentDevice: AVCaptureDevice?
    private var isConfigured = false

    private let pixelBufferLock = NSLock()
    private var _latestPixelBuffer: CVPixelBuffer?

    private var activeCaptureDelegate: PhotoCaptureDelegate?

    var latestPixelBuffer: CVPixelBuffer? {
        pixelBufferLock.lock()
        defer { pixelBufferLock.unlock() }
        return _latestPixelBuffer
    }

    func requestAndStart() {
        #if targetEnvironment(simulator)
        DispatchQueue.main.async {
            self.isAuthorized = true
            self.availableZoomStops = [0.5, 1.0, 2.0, 3.0]
        }
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async { self.isAuthorized = true }
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.isAuthorized = granted
                    self.permissionDenied = !granted
                }
                if granted { self.startSession() }
            }
        default:
            DispatchQueue.main.async {
                self.isAuthorized = false
                self.permissionDenied = true
            }
        }
        #endif
    }

    func startSession() {
        #if targetEnvironment(simulator)
        return
        #else
        sessionQueue.async {
            if !self.isConfigured {
                self.configureSession()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
        #endif
    }

    func stopSession() {
        #if targetEnvironment(simulator)
        return
        #else
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
        #endif
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: .back
        )
        guard let device = discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        currentDevice = device

        // Determine optical zoom stops (converting virtual device switch-over factors to 1x = wide lens)
        var stops: [CGFloat] = []
        let wideZoom: CGFloat
        if device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera {
            let factors = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) }
            wideZoom = factors.first ?? 2.0
            stops.append(0.5)
            stops.append(1.0)
            stops.append(2.0)
            if factors.count >= 2 {
                let tele = round((factors[1] / wideZoom) * 10) / 10
                if tele >= 2.5 { stops.append(tele) }
            }
        } else {
            wideZoom = 1.0
            stops = [1.0, 2.0]
        }

        // Start on 1x main wide-angle lens
        try? device.lockForConfiguration()
        device.videoZoomFactor = wideZoom
        if device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusMode = .continuousAutoFocus
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposureMode = .continuousAutoExposure
        }
        device.unlockForConfiguration()

        // Live 60 FPS BGRA video output for Metal viewfinder
        let videoOut = AVCaptureVideoDataOutput()
        videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOut.alwaysDiscardsLateVideoFrames = true
        videoOut.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOut) {
            session.addOutput(videoOut)
            if let conn = videoOut.connection(withMediaType: .video) {
                if conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
            }
        }

        // Still capture output (supports Apple ProRAW DNG on iPhone Pro)
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
            if photoOutput.isAppleProRAWSupported {
                photoOutput.isAppleProRAWEnabled = true
            }
            if let conn = photoOutput.connection(withMediaType: .video),
               conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
        }

        session.commitConfiguration()
        isConfigured = true

        let hasProRAW = photoOutput.isAppleProRAWSupported
        DispatchQueue.main.async {
            self.availableZoomStops = stops
            self.zoomFactor = 1.0
            self.supportsProRAW = hasProRAW
        }
    }

    func setZoom(displayFactor: CGFloat) {
        DispatchQueue.main.async {
            self.zoomFactor = displayFactor
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            let wideBase: CGFloat
            if device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera {
                wideBase = CGFloat(device.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 2.0)
            } else {
                wideBase = 1.0
            }
            let rawFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, displayFactor * wideBase))
            do {
                try device.lockForConfiguration()
                device.ramp(toVideoZoomFactor: rawFactor, withRate: 12.0)
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func focus(atNormalizedPoint pt: CGPoint) {
        DispatchQueue.main.async {
            self.focusIndicatorPoint = pt
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.focusIndicatorPoint == pt {
                self?.focusIndicatorPoint = nil
            }
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            // Convert portrait screen point (x, y) to landscape sensor coordinate (y, 1-x)
            let sensorPt = CGPoint(x: pt.y, y: 1.0 - pt.x)
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = sensorPt
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = sensorPt
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func toggleFlash() {
        switch flashMode {
        case .off: flashMode = .auto
        case .auto: flashMode = .on
        case .on: flashMode = .off
        @unknown default: flashMode = .off
        }
    }

    /// Captures a ProRAW DNG (when supported and enabled) or full-resolution HEIF still photo.
    func capturePhoto(completion: @escaping (Data, Bool) -> Void) {
        let haptic = UIImpactFeedbackGenerator(style: .heavy)
        haptic.prepare()
        haptic.impactOccurred()

        #if targetEnvironment(simulator)
        // Generate a rich synthetic studio test image on iOS Simulator for testing the full pipeline
        if let demoData = Self.makeSimulatorTestPhoto() {
            completion(demoData, false)
        }
        return
        #else
        DispatchQueue.main.async { self.isCapturing = true }
        let wantRAW = self.supportsProRAW && self.useProRAW
        let flash = self.flashMode

        sessionQueue.async {
            let settings: AVCapturePhotoSettings
            let captureIsRAW: Bool

            if wantRAW,
               let proRAWFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first(where: {
                   AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
               }) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: proRAWFormat)
                captureIsRAW = true
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                captureIsRAW = false
            } else {
                settings = AVCapturePhotoSettings()
                captureIsRAW = false
            }

            if self.photoOutput.supportedFlashModes.contains(flash) {
                settings.flashMode = flash
            }
            settings.photoQualityPrioritization = .quality

            let delegate = PhotoCaptureDelegate { [weak self] data, isRaw in
                DispatchQueue.main.async {
                    self?.isCapturing = false
                    self?.activeCaptureDelegate = nil
                    if let data {
                        completion(data, isRaw)
                    }
                }
            }
            self.activeCaptureDelegate = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
        #endif
    }

    private static func makeSimulatorTestPhoto() -> Data? {
        let size = CGSize(width: 1500, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.14, green: 0.24, blue: 0.42, alpha: 1).cgColor,
                UIColor(red: 0.88, green: 0.52, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.12, green: 0.11, blue: 0.10, alpha: 1).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            // Bright tungsten lamp circle to showcase physical optical halation
            UIColor(red: 1.0, green: 0.96, blue: 0.86, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: 1080, y: 180, width: 140, height: 140))

            // ColorChecker-like swatches
            let swatches: [UIColor] = [
                UIColor(red: 0.72, green: 0.55, blue: 0.44, alpha: 1),
                UIColor(red: 0.78, green: 0.24, blue: 0.22, alpha: 1),
                UIColor(red: 0.26, green: 0.58, blue: 0.32, alpha: 1),
                UIColor(red: 0.22, green: 0.38, blue: 0.72, alpha: 1),
                UIColor(red: 0.92, green: 0.78, blue: 0.22, alpha: 1),
                UIColor(white: 0.46, alpha: 1)
            ]
            for (i, c) in swatches.enumerated() {
                c.setFill()
                cg.fill(CGRect(x: 120 + CGFloat(i) * 190, y: 690, width: 155, height: 155))
            }
        }
        return img.jpegData(compressionQuality: 0.95)
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        pixelBufferLock.lock()
        _latestPixelBuffer = pb
        pixelBufferLock.unlock()
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let onComplete: (Data?, Bool) -> Void

    init(onComplete: @escaping (Data?, Bool) -> Void) {
        self.onComplete = onComplete
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if error != nil {
            onComplete(nil, false)
            return
        }
        onComplete(photo.fileDataRepresentation(), photo.isRawPhoto)
    }
}
