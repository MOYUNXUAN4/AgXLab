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
    @Published var halfPressLocked = false
    @Published var hardwareControlsFullscreen = false

    // Manual professional camera controls
    @Published var isManualMode = false
    @Published var manualAperture: Float = 0
    @Published var apertureRange: ClosedRange<Float>?
    @Published var manualFocusAvailable = true
    @Published var cameraMessage: String?
    @Published var changingInput = false
    private var portraitAngle: CGFloat = 90
    private var manualMainLens = false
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
    private var zoomObservation: NSKeyValueObservation?
    private var wideZoomBase: CGFloat = 1.0
    private var isConfigured = false

    private let pixelBufferLock = NSLock()
    private var frameNumber: UInt64 = 0
    var previewFrame: (pixel: CVPixelBuffer, number: UInt64)? {
        pixelBufferLock.lock()
        defer { pixelBufferLock.unlock() }
        guard let pixel = _latestPixelBuffer else { return nil }
        return (pixel, frameNumber)
    }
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
        guard !changingInput && !isCapturing else { return }
        changingInput = true
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            self.configureInput(for: nextPos)
        }
        #else
        DispatchQueue.main.async {
            self.cameraPosition = nextPos
            self.isManualMode = false
            self.isManualFocus = false
            self.changingInput = false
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

        if #available(iOS 18.0, *), session.supportsControls {
            session.setControlsDelegate(self, queue: sessionQueue)
        }

        session.commitConfiguration()
        isConfigured = true
        configureInput(for: position)
    }

    @discardableResult
    private func configureInput(for position: AVCaptureDevice.Position, mainLens: Bool = false) -> Bool {
        let deviceTypes: [AVCaptureDevice.DeviceType] = (position == .back)
            ? (mainLens ? [.builtInWideAngleCamera] : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera])
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: position
        )
        guard let device = discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else {
            reportFailure("无法打开该镜头，已保留原取景。")
            return false
        }
        session.beginConfiguration()
        if let oldInput = currentInput { session.removeInput(oldInput) }
        guard session.canAddInput(input) else {
            if let old = currentInput, session.canAddInput(old) { session.addInput(old) }
            session.commitConfiguration()
            reportFailure("切换镜头失败，请重试。")
            return false
        }
        manualMainLens = mainLens
        pixelBufferLock.lock()
        _latestPixelBuffer = nil
        pixelBufferLock.unlock()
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

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.videoZoomFactor = max(device.minAvailableVideoZoomFactor,min(wideZoom,device.maxAvailableVideoZoomFactor))
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        } catch { reportFailure("镜头正在使用中，未能重置曝光。") }

        if photoOutput.isAppleProRAWSupported { photoOutput.isAppleProRAWEnabled = true }
        // Use a sensor-relative portrait angle, independent of gravity, for the fixed portrait UI.
        let coordinator = AVCaptureDevice.RotationCoordinator(device:device,previewLayer:nil)
        let requested: CGFloat
        #if AGX_LEGACY_SDK
        requested = -1
        #else
        if #available(iOS 27.0, *) {
            requested = coordinator.videoRotationAngleRelative(toDeviceOrientation:.portrait)
        } else {
            requested = -1
        }
        #endif
        for output in [videoOutput as AVCaptureOutput, photoOutput as AVCaptureOutput] {
            guard let conn = output.connection(with:.video) else { continue }
            if requested >= 0 && conn.isVideoRotationAngleSupported(requested) {
                conn.videoRotationAngle = requested
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = position == .front
            }
            if output === videoOutput { portraitAngle = conn.videoRotationAngle }
        }

        let fmt = device.activeFormat
        let isoLo = max(25, fmt.minISO)
        let isoHi = min(6400, fmt.maxISO)
        let curISO = max(isoLo, min(isoHi, device.iso))
        let durMin = max(1.0 / 8000.0, CMTimeGetSeconds(fmt.minExposureDuration))
        let durMax = min(0.5, CMTimeGetSeconds(fmt.maxExposureDuration))
        let curDur = max(durMin, min(durMax, CMTimeGetSeconds(device.exposureDuration)))
        let hasProRAW = (position == .back) && photoOutput.isAppleProRAWSupported

        wideZoomBase = wideZoom
        configureHardwareControls(for: device)
        observeHardwareZoom(for: device, wideBase: wideZoom)

        session.commitConfiguration()
        let supportsFocus = device.isLockingFocusWithCustomLensPositionSupported
        let fNumber = device.lensAperture
        let range = Self.apertureLimits(device)
        DispatchQueue.main.async {
            self.cameraPosition = position
            self.changingInput = false
            self.isManualMode = false
            self.isManualFocus = false
            self.manualFocusAvailable = supportsFocus
            self.manualAperture = fNumber
            self.apertureRange = range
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
        return true
    }

    private func reportFailure(_ message:String) {
        DispatchQueue.main.async {
            self.changingInput = false
            self.cameraMessage = message
        }
    }

    func setManualMode(_ enabled: Bool) {
        guard !changingInput && !isCapturing else { return }
        #if targetEnvironment(simulator)
        isManualMode = enabled
        if !enabled { isManualFocus = false }
        #else
        changingInput = true
        sessionQueue.async {
            if !enabled && self.manualMainLens {
                self.configureInput(for:.back)
                return
            }
            // The physical wide camera exposes controls that a virtual multi-camera may hide.
            if enabled, let active = self.currentDevice, active.position == .back, active.isVirtualDevice {
                guard self.configureInput(for:.back,mainLens:true) else { return }
            }
            guard let device = self.currentDevice else { self.reportFailure("相机还未就绪。"); return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if enabled {
                    let fmt = device.activeFormat
                    let iso = min(fmt.maxISO,max(fmt.minISO,device.iso))
                    let seconds = max(CMTimeGetSeconds(fmt.minExposureDuration),min(0.5,CMTimeGetSeconds(device.exposureDuration)))
                    let span = Self.safeDuration(seconds, format:fmt)
                    let aperture = device.lensAperture
                    guard Self.setExposure(device,aperture,span,iso) else {
                        self.reportFailure("当前镜头不支持手动曝光，请切换后置主摄。")
                        if self.manualMainLens { self.sessionQueue.async { self.configureInput(for:.back) } }
                        return
                    }
                    DispatchQueue.main.async {
                        self.manualAperture = aperture
                        self.manualISO = iso
                        self.manualShutterLog2 = Float(log2(seconds))
                    }
                } else {
                    if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                    if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                }
                DispatchQueue.main.async {
                    self.isManualMode = enabled
                    self.changingInput = false
                    self.isManualFocus = false
                }
            } catch { self.reportFailure("无法锁定曝光，请稍后重试。") }
        }
        #endif
    }

    private static func apertureLimits(_ device: AVCaptureDevice) -> ClosedRange<Float>? {
        #if AGX_LEGACY_SDK
        return nil
        #else
        guard #available(iOS 27.0, *) else { return nil }
        let fmt = device.activeFormat
        let low = fmt.minLensAperture, high = fmt.maxLensAperture
        guard low.isFinite, high.isFinite, low > 0, high > low else { return nil }
        return low...high
        #endif
    }

    // The caller holds the device configuration lock.
    private static func setExposure(_ device:AVCaptureDevice, _ aperture:Float, _ duration:CMTime, _ iso:Float) -> Bool {
        guard device.isExposureModeSupported(.custom) else { return false }
        #if !AGX_LEGACY_SDK
        if #available(iOS 27.0, *), let range = apertureLimits(device) {
            let f = min(range.upperBound,max(range.lowerBound,aperture))
            guard device.activeFormat.supportsExposureModeCustom(lensAperture:f,duration:duration,iso:iso) else { return false }
            device.setExposureModeCustom(lensAperture:f,duration:duration,iso:iso,completionHandler:nil)
            return true
        }
        #endif
        device.setExposureModeCustom(duration:duration,iso:iso,completionHandler:nil)
        return true
    }

    private static func safeDuration(_ seconds:Double, format:AVCaptureDevice.Format) -> CMTime {
        let duration = CMTimeMakeWithSeconds(seconds,preferredTimescale:1_000_000_000)
        if CMTimeCompare(duration,format.minExposureDuration) < 0 { return format.minExposureDuration }
        if CMTimeCompare(duration,format.maxExposureDuration) > 0 { return format.maxExposureDuration }
        return duration
    }

    func applyManualExposure(iso: Float, shutterLog2: Float) {
        #if !targetEnvironment(simulator)
        let requested = manualAperture
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            let fmt = device.activeFormat
            let safeISO = max(fmt.minISO,min(fmt.maxISO,iso))
            let duration = Self.safeDuration(Double(pow(2.0,shutterLog2)),format:fmt)
            let aperture = requested
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if Self.setExposure(device,aperture,duration,safeISO) { return }
            } catch {}
            DispatchQueue.main.async {
                self.manualAperture = device.lensAperture
                self.manualISO = device.iso
                self.manualShutterLog2 = Float(log2(max(0.000001,CMTimeGetSeconds(device.exposureDuration))))
                self.cameraMessage = "镜头不支持这组参数，已恢复实际读数。"
            }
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

    static func sensorPoint(_ point:CGPoint, angle:CGFloat, mirrored:Bool) -> CGPoint {
        let x = mirrored ? 1 - point.x : point.x
        let y = point.y
        switch Int((angle / 90).rounded()) & 3 {
        case 1: return CGPoint(x:y,y:1-x)
        case 2: return CGPoint(x:1-x,y:1-y)
        case 3: return CGPoint(x:1-y,y:x)
        default: return CGPoint(x:x,y:y)
        }
    }

    func focus(atNormalizedPoint pt: CGPoint, aspect: FilmAspectRatio) {
        var source = pt
        if let buffer = latestPixelBuffer {
            let crop = FilmEngine.cropRect(sourceWidth: CVPixelBufferGetWidth(buffer),
                                           sourceHeight: CVPixelBufferGetHeight(buffer), aspect: aspect)
            source.x = CGFloat(crop.x) + source.x * CGFloat(crop.z)
            source.y = CGFloat(crop.y) + source.y * CGFloat(crop.w)
        }
        let cropped = source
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
                let sensorPt = Self.sensorPoint(cropped,angle:self.portraitAngle,mirrored:device.position == .front)
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = sensorPt
                    device.focusMode = .autoFocus
                }
                if device.exposureMode != .custom && device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) {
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

    private func configureHardwareControls(for device: AVCaptureDevice) {
        #if !targetEnvironment(simulator)
        if #available(iOS 18.0, *), session.supportsControls {
            for existing in session.controls {
                session.removeControl(existing)
            }
            let zoomSlider = AVCaptureSystemZoomSlider(device: device)
            if session.canAddControl(zoomSlider) {
                session.addControl(zoomSlider)
            }
            let exposureSlider = AVCaptureSystemExposureBiasSlider(device: device)
            if session.canAddControl(exposureSlider) {
                session.addControl(exposureSlider)
            }
        }
        #endif
    }

    private func observeHardwareZoom(for device: AVCaptureDevice, wideBase: CGFloat) {
        zoomObservation?.invalidate()
        let base = max(0.5, wideBase)
        zoomObservation = device.observe(\.videoZoomFactor, options: [.new]) { [weak self] dev, _ in
            let display = max(0.5, ((dev.videoZoomFactor / base) * 10).rounded() / 10)
            DispatchQueue.main.async {
                guard let self else { return }
                if abs(self.zoomFactor - display) >= 0.05 {
                    self.zoomFactor = display
                }
            }
        }
    }

    /// Half-press / shutter-begin AE/AF focus preparation for Apple Camera Control & hardware shutter buttons.
    func beginHalfPressFocusLock(aspect: FilmAspectRatio) {
        let center = CGPoint(x: 0.5, y: 0.5)
        DispatchQueue.main.async {
            self.halfPressLocked = true
            self.focusIndicatorPoint = center
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #if !targetEnvironment(simulator)
        var source = center
        if let buffer = latestPixelBuffer {
            let crop = FilmEngine.cropRect(sourceWidth: CVPixelBufferGetWidth(buffer),
                                           sourceHeight: CVPixelBufferGetHeight(buffer), aspect: aspect)
            source.x = CGFloat(crop.x) + source.x * CGFloat(crop.z)
            source.y = CGFloat(crop.y) + source.y * CGFloat(crop.w)
        }
        let target = source
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let sensorPt = Self.sensorPoint(target, angle: self.portraitAngle, mirrored: device.position == .front)
                if !self.isManualFocus, device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = sensorPt
                    device.focusMode = .autoFocus
                }
                if device.exposureMode != .custom, device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = sensorPt
                    device.exposureMode = .autoExpose
                }
            } catch {}
        }
        #endif
    }

    /// Releases half-press AE/AF lock after full capture or cancellation.
    func endHalfPressFocusLock(restoreContinuous: Bool) {
        DispatchQueue.main.async {
            self.halfPressLocked = false
            self.focusIndicatorPoint = nil
        }
        guard restoreContinuous else { return }
        #if !targetEnvironment(simulator)
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if !self.isManualFocus, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.exposureMode != .custom, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
            } catch {}
        }
        #endif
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
        let manual = self.isManualMode
        let flash = manual ? AVCaptureDevice.FlashMode.off : self.flashMode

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
            settings.photoQualityPrioritization = manual ? .speed : .quality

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
        frameNumber &+= 1
        _latestPixelBuffer = pb
        pixelBufferLock.unlock()
    }
}

@available(iOS 18.0, *)
extension CameraController: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}

    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {
        DispatchQueue.main.async {
            self.hardwareControlsFullscreen = true
        }
    }

    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {
        DispatchQueue.main.async {
            self.hardwareControlsFullscreen = false
        }
    }

    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {
        DispatchQueue.main.async {
            self.hardwareControlsFullscreen = false
        }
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
