import AVFoundation
import CoreVideo
import Foundation
import UIKit

/// Manages real-time 60 FPS camera streaming to Metal, front/back switching, manual shutter/ISO/focus, and ProRAW DNG / HEIF capture.
final class CameraController: NSObject, ObservableObject {
    @Published var isAuthorized = false
    @Published var permissionDenied = false
    @Published var supportsProRAW = false
    @Published var useProRAW = false
    @Published var cameraPosition: AVCaptureDevice.Position = .back
    @Published var zoomFactor: CGFloat = 1.0
    @Published var availableZoomStops: [CGFloat] = [1.0, 2.0]
    @Published var isCapturing = false
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var focusIndicatorPoint: CGPoint?

    // Manual professional camera controls
    @Published var isManualMode = false
    @Published var manualISO: Float = 200
    @Published var minISO: Float = 50
    @Published var maxISO: Float = 3200
    /// log2(shutterSeconds): -12 = 1/4096s, -7 = 1/128s, -2 = 1/4s
    @Published var manualShutterLog2: Float = -7.0
    @Published var minShutterLog2: Float = -12.0
    @Published var maxShutterLog2: Float = -2.0
    @Published var isManualFocus = false
    @Published var manualFocusPosition: Float = 0.5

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
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private var currentInput: AVCaptureDeviceInput?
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

    static func formatShutter(log2Seconds: Float) -> String {
        let sec = pow(2.0, log2Seconds)
        if sec >= 0.5 {
            return String(format: "%.1fs", sec)
        }
        let denom = max(2, Int(round(1.0 / sec)))
        return "1/\(denom)s"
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
                self.configureSession(position: .back)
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

    /// Toggles between rear multi-lens system and front selfie camera.
    func switchCamera() {
        let nextPos: AVCaptureDevice.Position = (cameraPosition == .back) ? .front : .back
        DispatchQueue.main.async {
            self.cameraPosition = nextPos
            self.isManualMode = false
            self.isManualFocus = false
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            self.configureInput(for: nextPos)
        }
        #else
        DispatchQueue.main.async {
            self.availableZoomStops = (nextPos == .front) ? [1.0] : [0.5, 1.0, 2.0, 3.0]
            self.zoomFactor = 1.0
        }
        #endif
    }

    private func configureSession(position: AVCaptureDevice.Position) {
        session.beginConfiguration()
        session.sessionPreset = .photo

        // Video output
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

        // Photo output
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
        }

        session.commitConfiguration()
        isConfigured = true
        configureInput(for: position)
    }

    private func configureInput(for position: AVCaptureDevice.Position) {
        session.beginConfiguration()

        if let oldInput = currentInput {
            session.removeInput(oldInput)
            currentInput = nil
        }

        let deviceTypes: [AVCaptureDevice.DeviceType] = (position == .back)
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: position
        )
        guard let device = discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        currentInput = input
        currentDevice = device

        var stops: [CGFloat] = []
        let wideZoom: CGFloat
        if position == .back && (device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera) {
            let factors = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) }
            wideZoom = factors.first ?? 2.0
            stops = [0.5, 1.0, 2.0]
            if factors.count >= 2 {
                let tele = round((factors[1] / wideZoom) * 10) / 10
                if tele >= 2.5 { stops.append(tele) }
            }
        } else if position == .back {
            wideZoom = 1.0
            stops = [1.0, 2.0]
        } else {
            wideZoom = 1.0
            stops = [1.0]
        }

        try? device.lockForConfiguration()
        device.videoZoomFactor = wideZoom
        if device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusMode = .continuousAutoFocus
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposureMode = .continuousAutoExposure
        }
        device.unlockForConfiguration()

        if let conn = videoOutput.connection(with: .video) {
            if conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
            if conn.isVideoMirroringSupported {
                conn.isVideoMirrored = (position == .front)
            }
        }

        if photoOutput.isAppleProRAWSupported {
            photoOutput.isAppleProRAWEnabled = true
        }
        if let conn = photoOutput.connection(with: .video) {
            if conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
            if conn.isVideoMirroringSupported {
                conn.isVideoMirrored = (position == .front)
            }
        }

        let fmt = device.activeFormat
        let isoLo = max(25, fmt.minISO)
        let isoHi = min(6400, fmt.maxISO)
        let curISO = max(isoLo, min(isoHi, device.iso))
        let durMin = max(1.0 / 8000.0, CMTimeGetSeconds(fmt.minExposureDuration))
        let durMax = min(0.5, CMTimeGetSeconds(fmt.maxExposureDuration))
        let curDur = max(durMin, min(durMax, CMTimeGetSeconds(device.exposureDuration)))
        let hasProRAW = (position == .back) && photoOutput.isAppleProRAWSupported

        session.commitConfiguration()

        DispatchQueue.main.async {
            self.availableZoomStops = stops
            self.zoomFactor = 1.0
            self.supportsProRAW = hasProRAW
            if !hasProRAW { self.useProRAW = false }
            self.minISO = isoLo
            self.maxISO = isoHi
            self.manualISO = curISO
            self.minShutterLog2 = Float(log2(durMin))
            self.maxShutterLog2 = Float(log2(durMax))
            self.manualShutterLog2 = Float(log2(curDur))
            self.manualFocusPosition = device.lensPosition
        }
    }

    // MARK: - Manual Shutter, ISO, and Focus

    func setManualMode(_ enabled: Bool) {
        DispatchQueue.main.async {
            self.isManualMode = enabled
            if !enabled {
                self.isManualFocus = false
            }
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if enabled {
                    let curISO = max(device.activeFormat.minISO, min(device.activeFormat.maxISO, device.iso))
                    let curDur = CMTimeGetSeconds(device.exposureDuration)
                    let clampedDur = max(CMTimeGetSeconds(device.activeFormat.minExposureDuration),
                                         min(0.5, curDur))
                    if device.isExposureModeSupported(.custom) {
                        device.setExposureModeCustom(
                            duration: CMTimeMakeWithSeconds(clampedDur, preferredTimescale: 1_000_000),
                            iso: curISO,
                            completionHandler: nil
                        )
                    }
                    let lensPos = device.lensPosition
                    DispatchQueue.main.async {
                        self.manualISO = curISO
                        self.manualShutterLog2 = Float(log2(max(clampedDur, 1.0 / 8000.0)))
                        self.manualFocusPosition = lensPos
                    }
                } else {
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                }
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func applyManualExposure(iso: Float, shutterLog2: Float) {
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice, device.isExposureModeSupported(.custom) else { return }
            let fmt = device.activeFormat
            let clampedISO = max(fmt.minISO, min(fmt.maxISO, iso))
            let reqSec = Double(pow(2.0, shutterLog2))
            let minSec = CMTimeGetSeconds(fmt.minExposureDuration)
            let maxSec = min(0.5, CMTimeGetSeconds(fmt.maxExposureDuration))
            let clampedSec = max(minSec, min(maxSec, reqSec))
            let duration = CMTimeMakeWithSeconds(clampedSec, preferredTimescale: 1_000_000)
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(duration: duration, iso: clampedISO, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func applyManualFocus(lensPosition: Float) {
        DispatchQueue.main.async {
            self.isManualFocus = true
            self.manualFocusPosition = lensPosition
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice, device.isLockingFocusWithCustomLensPositionSupported else { return }
            let clamped = max(0.0, min(1.0, lensPosition))
            do {
                try device.lockForConfiguration()
                device.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func restoreAutoFocus() {
        DispatchQueue.main.async {
            self.isManualFocus = false
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice, device.isFocusModeSupported(.continuousAutoFocus) else { return }
            do {
                try device.lockForConfiguration()
                device.focusMode = .continuousAutoFocus
                device.unlockForConfiguration()
            } catch {}
        }
        #endif
    }

    func setZoom(displayFactor: CGFloat) {
        DispatchQueue.main.async {
            self.zoomFactor = displayFactor
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            let wideBase: CGFloat
            if self.cameraPosition == .back && (device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera) {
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

    func focus(atNormalizedPoint pt: CGPoint, aspect: FilmAspectRatio, reversed: Bool) {
        var source = CGPoint(x: reversed ? 1 - pt.x : pt.x, y: pt.y)
        if let buffer = latestPixelBuffer {
            let crop = FilmEngine.cropRect(sourceWidth: CVPixelBufferGetWidth(buffer),
                                           sourceHeight: CVPixelBufferGetHeight(buffer), aspect: aspect)
            source.x = CGFloat(crop.x) + source.x * CGFloat(crop.z)
            source.y = CGFloat(crop.y) + source.y * CGFloat(crop.w)
        }
        let sensorPt = CGPoint(x: source.y, y: cameraPosition == .front ? source.x : 1 - source.x)
        DispatchQueue.main.async {
            self.focusIndicatorPoint = pt
            self.isManualFocus = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.focusIndicatorPoint == pt {
                self?.focusIndicatorPoint = nil
            }
        }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = sensorPt
                    device.focusMode = .autoFocus
                }
                if !self.isManualMode && device.isExposurePointOfInterestSupported {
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
            if wantRAW,
               let proRAWFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first(where: {
                   AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
               }) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: proRAWFormat)
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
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
            UIColor(red: 1.0, green: 0.96, blue: 0.86, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: 1080, y: 180, width: 140, height: 140))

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
