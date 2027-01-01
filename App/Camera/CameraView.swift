import AVFoundation
import AVKit
import MetalKit
import SwiftUI

struct CameraView: View {
    @ObservedObject var store: LightTableStore
    @Binding var activeRecipe: DevelopRecipe
    var onOpenLightTable: () -> Void
    var onOpenFrame: (DarkroomFrame) -> Void

    private enum ManualDialKind: String, CaseIterable, Identifiable {
        case aperture = "光圈"
        case shutter = "快门"
        case iso = "ISO"
        case focus = "对焦"
        var id: String { rawValue }
    }

    @StateObject private var camera = CameraController()
    @State private var showStockSheet = false
    @State private var showQuickLab = false
    @AppStorage("finder.grid") private var showGrid = true
    @State private var shutterFlash = false
    @State private var activeManualDial: ManualDialKind = .shutter

    private let brass = Color(red:0.92,green:0.68,blue:0.28)

    private var currentStock: FilmStock {
        FilmPack.shared.film(id: activeRecipe.filmId)
    }

    private var viewfinderAspect: CGFloat {
        switch activeRecipe.aspectRatio {
        case .full35: return 2.0 / 3.0
        case .fourThree: return 3.0 / 4.0
        case .square6x6: return 1.0
        case .rbPortrait: return 6.0 / 7.0
        case .rbLandscape: return 7.0 / 6.0
        case .xpan: return 65.0 / 24.0
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white:0.16), Color(white:0.045), Color(white:0.10)], startPoint:.top, endPoint:.bottom).ignoresSafeArea()
            VStack(spacing: 0) {
                topMechanicalBar
                    .opacity(camera.hardwareControlsFullscreen ? 0 : 1)
                finder
                // Exposure compensation / manual dial directly beneath viewfinder
                exposureControlStrip
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .opacity(camera.hardwareControlsFullscreen ? 0 : 1)
                // Zoom & mode bar directly above shutter deck
                zoomAndGaugeBar
                    .opacity(camera.hardwareControlsFullscreen ? 0 : 1)
                // Bottom shutter deck
                bottomDeck
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .opacity(camera.hardwareControlsFullscreen ? 0 : 1)
            }
            .animation(.easeInOut(duration: 0.18), value: camera.hardwareControlsFullscreen)

            HardwareShutterBridge(
                isEnabled: !showStockSheet && !showQuickLab && !camera.permissionDenied && !camera.changingInput,
                onBegan: {
                    guard !camera.isCapturing else { return }
                    camera.beginHalfPressFocusLock(aspect: activeRecipe.aspectRatio)
                },
                onEnded: {
                    guard !camera.isCapturing else {
                        camera.endHalfPressFocusLock(restoreContinuous: true)
                        return
                    }
                    triggerShutter()
                    camera.endHalfPressFocusLock(restoreContinuous: true)
                },
                onCancelled: {
                    camera.endHalfPressFocusLock(restoreContinuous: true)
                }
            )
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        }
        .onAppear {
            camera.requestAndStart()
            #if DEBUG && targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-demo-manual") { camera.setManualMode(true); activeRecipe.showDateImprint = true }
            if args.contains("-demo-cabinet"), let first = store.frames.first {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { onOpenFrame(first) }
            } else if (args.contains("-demo-editor") || args.contains("-demo-cabinet")) && store.frames.isEmpty {
                camera.capturePhoto { data, _ in
                    var demo = activeRecipe
                    demo.showDateImprint = true
                    demo.styleStrength = 35
                    if let item = store.addFrame(data:data,isProRAW:false,recipe:demo) {
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { onOpenFrame(item) }
                    }
                }
            }
            #endif
        }
        .tint(brass)
        .alert("拍摄设置",isPresented:Binding(get:{camera.cameraMessage != nil},set:{ if !$0 { camera.cameraMessage = nil } })) {
            Button("知道了") { camera.cameraMessage = nil }
        } message: { Text(camera.cameraMessage ?? "") }
        .onDisappear {
            camera.stopSession()
        }
        .sheet(isPresented: $showStockSheet) {
            FilmStockSheet(activeRecipe: $activeRecipe)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQuickLab) {
            QuickDarkroomSheet(recipe: $activeRecipe, store: store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var finder: some View {
        GeometryReader { geo in
            let d: CGFloat = 2
            let w = max(1, min(geo.size.width-2*d, (geo.size.height-2*d)*viewfinderAspect))
            let h = w / viewfinderAspect
            ZStack {
                RoundedRectangle(cornerRadius:5).strokeBorder(.white.opacity(0.18),lineWidth:1)
                viewfinderStage
                    .frame(width:w,height:h)
                    .background(.black)
                    .clipped()
                    .overlay { if shutterFlash { Color.black.opacity(0.92) } }
                    .animation(.easeOut(duration:0.12),value:shutterFlash)
            }
            .frame(width:w+2*d,height:h+2*d)
            .position(x:geo.size.width/2,y:geo.size.height/2)
        }
        .padding(.horizontal,10)
    }

    private var topMechanicalBar: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("画幅",selection:$activeRecipe.aspectRatio) {
                    ForEach(FilmAspectRatio.allCases) { ratio in Text(ratio.rawValue).tag(ratio) }
                }
                Picker("底片规格",selection:$activeRecipe.filmGauge) {
                    ForEach(FilmGauge.allCases) { gauge in Text(gauge.displayName).tag(gauge) }
                }
            } label: {
                HStack(spacing:6) {
                    Image(systemName:"aspectratio").foregroundStyle(brass)
                    Text("\(activeRecipe.aspectRatio.rawValue) · \(activeRecipe.filmGauge.shortLabel)")
                        .font(.system(size:13,weight:.semibold,design:.monospaced))
                    Image(systemName:"chevron.down").font(.caption2)
                }.frame(minHeight:44)
            }.accessibilityLabel("画幅和底片规格")
            Spacer(minLength:0)
            // Standalone Flash button (directly toggle Off / Auto / On)
            Button {
                camera.toggleFlash()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: flashIconName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(camera.flashMode == .off ? .white.opacity(0.72) : brass)
                    .frame(width: 38, height: 44)
            }
            .disabled(camera.isManualMode)
            .opacity(camera.isManualMode ? 0.32 : 1)
            .accessibilityLabel("闪光灯，\(flashAccessibilityText)")

            // Recipes & quick darkroom button (swapped from bottom-right)
            Button { showQuickLab = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "dial.medium.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(brass)
                    Text(activeRecipe.styleStrength == 100 ? "配方" : "配方 \(Int(activeRecipe.styleStrength))%")
                        .font(.system(size: 12, weight: .bold))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                .frame(minHeight: 44)
            }
            .accessibilityLabel("配方与风格参数")

            settingsMenu
        }
        .lineLimit(1).minimumScaleFactor(0.68)
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal,14).padding(.vertical,4)
    }

    private var flashAccessibilityText: String {
        switch camera.flashMode {
        case .off: return "关闭"
        case .auto: return "自动"
        case .on: return "开启"
        @unknown default: return "关闭"
        }
    }

    private var settingsMenu: some View {
        Menu {
            Section("取景") {
                Toggle("构图网格",isOn:$showGrid)
            }
            Section("拍摄") {
                if camera.supportsProRAW { Toggle("Apple ProRAW",isOn:$camera.useProRAW) }
                Toggle("日期印记",isOn:$activeRecipe.showDateImprint)
                Toggle("胶片黑边",isOn:$activeRecipe.showFilmBorder)
            }
        } label: {
            Image(systemName:"slider.horizontal.3").frame(width:36,height:44)
        }.accessibilityLabel("取景与拍摄设置")
    }

    private var flashIconName: String {
        switch camera.flashMode {
        case .off: return "bolt.slash"
        case .auto: return "bolt.badge.automatic"
        case .on: return "bolt.fill"
        @unknown default: return "bolt.slash"
        }
    }

    @ViewBuilder
    private var viewfinderStage: some View {
        GeometryReader { geo in
            ZStack {
                if camera.permissionDenied {
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(brass)
                        Text("需要相机权限")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("请在 iOS「设置」中允许 AgXLab 访问相机以启用实时光谱取景器，或者直接切到「灯箱」导入相册照片冲洗。")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                } else if camera.isSimulator {
                    ZStack {
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.16, blue: 0.24), Color(red: 0.26, green: 0.18, blue: 0.12), Color(white: 0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        VStack(spacing: 8) {
                            Text("METAL 物理光谱取景器 · \(activeRecipe.filmGauge.displayName)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(brass)
                            Text(currentStock.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(camera.cameraPosition == .front ? "前置镜头模式" : "点击快门拍摄模拟影棚测试色卡")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                } else {
                    LiveMetalViewfinder(camera: camera, recipe: activeRecipe)

                }

                if showGrid && !camera.permissionDenied {
                    FinderGlass()
                }

                if activeRecipe.showDateImprint && !camera.permissionDenied {
                    TimelineView(.periodic(from: .now, by: 60)) { time in
                        Canvas { context, size in
                            context.withCGContext { QuartzDate.draw(time.date, in:$0, imageSize:size) }
                        }
                    }.allowsHitTesting(false)
                }
                if camera.halfPressLocked {
                    VStack {
                        Text("AE / AF 锁定")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(brass))
                            .padding(.top, 10)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
                if let pt = camera.focusIndicatorPoint {
                    Rectangle()
                        .strokeBorder(brass, lineWidth: 1.5)
                        .frame(width: 64, height: 64)
                        .position(x: pt.x * geo.size.width, y: pt.y * geo.size.height)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let norm = CGPoint(
                    x: max(0, min(1, location.x / max(geo.size.width, 1))),
                    y: max(0, min(1, location.y / max(geo.size.height, 1)))
                )
                camera.focus(atNormalizedPoint: norm, aspect: activeRecipe.aspectRatio)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    private var zoomAndGaugeBar: some View {
        let nearestStop = camera.availableZoomStops.min { abs($0 - camera.zoomFactor) < abs($1 - camera.zoomFactor) }
        return HStack(spacing: 2) {
            Button {
                activeManualDial = .shutter
                camera.setManualMode(!camera.isManualMode)
            } label: {
                HStack(spacing:3) {
                    Text(camera.isManualMode ? "M 手动" : "A 自动").font(.system(size:12,weight:.bold))
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:9))
                }.foregroundStyle(brass).frame(width:72,height:42)
            }.disabled(camera.changingInput || camera.isCapturing)
            Spacer(minLength:0)
            ForEach(camera.availableZoomStops, id:\.self) { stop in
                let exact = abs(camera.zoomFactor - stop) < 0.08
                let active = exact || (nearestStop == stop)
                let shownFactor = (active && !exact) ? camera.zoomFactor : stop
                Button {
                    camera.setZoom(displayFactor:stop)
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(String(format: shownFactor.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f×" : "%.1f×", Double(shownFactor)))
                        .font(.system(size:12,weight:.semibold,design:.monospaced))
                        .foregroundStyle(active ? brass : .white.opacity(0.74))
                        .frame(minWidth:32,maxWidth:46,minHeight:42)
                        .overlay(alignment:.bottom) {
                            if active { Capsule().fill(brass).frame(width:16,height:2).padding(.bottom,7) }
                        }
                }
            }
            Spacer(minLength:0)
            if camera.supportsProRAW {
                Button { camera.useProRAW.toggle() } label: {
                    Text("RAW").font(.system(size:11,weight:.heavy))
                        .foregroundStyle(camera.useProRAW ? brass : .gray)
                        .frame(width:37,height:42)
                }
            }
            Button { camera.switchCamera() } label: {
                Image(systemName:"arrow.triangle.2.circlepath.camera").frame(width:42,height:42)
            }.accessibilityLabel("切换前后镜头")
        }
        .padding(.horizontal,8).buttonStyle(.plain)
    }

    @ViewBuilder
    private var exposureControlStrip: some View {
        if camera.isManualMode {
            manualControlStrip
        } else {
            MechanicalDialView(
                title: "曝光补偿 (EV)",
                value: $activeRecipe.exposureEV,
                range: -3.0...3.0,
                step: 0.1,
                defaultValue: 0.0,
                formatValue: { v in String(format: "%+.1f EV", v) }, accentColor: brass
            )
        }
    }

    private var bottomDeck: some View {
        HStack(alignment: .center) {
            // Left: Last frame thumbnail
            Button {
                if let latest = store.frames.first {
                    onOpenFrame(latest)
                } else {
                    onOpenLightTable()
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(white: 0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        )
                    if let latest = store.frames.first, let thumb = store.thumbnail(for: latest) {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    } else {
                        Image(systemName: "photo.stack")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)

            Spacer()

            Button { triggerShutter() } label: {
                ReleaseButtonFace(busy: camera.isCapturing)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("拍照")
            .disabled(camera.isCapturing || camera.permissionDenied || camera.changingInput)

            Spacer()

            // Right: Film stock switcher with 3D roll preview (swapped from top-right)
            Button {
                showStockSheet = true
            } label: {
                VStack(spacing: 2) {
                    if activeRecipe.post.neutralBase {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 20))
                            .foregroundStyle(brass)
                            .frame(height: 32)
                    } else {
                        FilmCartridge(stock: currentStock, width: 24, height: 34)
                    }
                    Text(activeRecipe.post.neutralBase ? "中性" : currentStock.shortCode)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                }
                .frame(width: 62, height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(white: 0.11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更换胶卷，\(currentStock.name)")
        }
    }

    private var manualControlStrip: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(ManualDialKind.allCases) { kind in
                    let active = activeManualDial == kind
                    Button {
                        if kind == .focus && activeManualDial == .focus && camera.isManualFocus {
                            camera.restoreAutoFocus()
                        } else {
                            activeManualDial = kind
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        let subtitle: String = {
                            switch kind {
                            case .aperture: return camera.manualAperture > 0 ? String(format:"ƒ/%.1f",camera.manualAperture) : "—"
                            case .shutter: return CameraController.formatShutter(log2Seconds: camera.manualShutterLog2)
                            case .iso: return "\(Int(camera.manualISO))"
                            case .focus: return camera.isManualFocus ? String(format: "%.2f", camera.manualFocusPosition) : "AF"
                            }
                        }()
                        VStack(spacing: 2) {
                            Text(kind.rawValue)
                            Text(subtitle)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(active ? .black : .white.opacity(0.78))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius:7).fill(active ? brass : Color(white: 0.13)))
                    }
                    .buttonStyle(.plain)
                }
            }

            switch activeManualDial {
            case .aperture:
                if let range = camera.apertureRange {
                    MechanicalDialView(title:"光圈 · 数值越小，进光越多",value:Binding(
                        get:{camera.manualAperture},
                        set:{ number in
                            camera.manualAperture = number
                            camera.applyManualExposure(iso:camera.manualISO,shutterLog2:camera.manualShutterLog2)
                        }),range:range,step:0.1,defaultValue:range.lowerBound,
                        formatValue:{String(format:"ƒ/%.1f",$0)})
                } else {
                    Text("当前镜头或系统未开放可调光圈。可用快门和 ISO 调整亮度。")
                        .font(.caption).foregroundStyle(.secondary).frame(height:60)
                }
            case .shutter:
                MechanicalDialView(
                    title: camera.cameraPosition == .back ? "主摄 · 快门越快越能定格运动" : "快门 · 越快越能定格运动",
                    value: Binding(
                        get: { camera.manualShutterLog2 },
                        set: { newVal in
                            camera.manualShutterLog2 = newVal
                            camera.applyManualExposure(iso: camera.manualISO, shutterLog2: newVal)
                        }
                    ),
                    range: camera.minShutterLog2...camera.maxShutterLog2,
                    step: 0.25,
                    defaultValue: min(camera.maxShutterLog2,max(camera.minShutterLog2,-7.0)),
                    formatValue: { CameraController.formatShutter(log2Seconds: $0) }
                )

            case .iso:
                MechanicalDialView(
                    title: "ISO · 越高越亮，噪点也越多",
                    value: Binding(
                        get: { camera.manualISO },
                        set: { newVal in
                            camera.manualISO = newVal
                            camera.applyManualExposure(iso: newVal, shutterLog2: camera.manualShutterLog2)
                        }
                    ),
                    range: camera.minISO...max(camera.minISO + 50, camera.maxISO),
                    step: 25,
                    defaultValue: min(camera.maxISO, max(camera.minISO, Float(currentStock.iso))),
                    formatValue: { "ISO \(Int($0))" }
                )

            case .focus:
                if !camera.manualFocusAvailable {
                    Text("当前镜头不支持手动对焦，可点按画面尝试自动对焦。")
                        .font(.caption).foregroundStyle(.secondary).frame(height:60)
                } else {
                MechanicalDialView(
                    title: camera.isManualFocus ? "手动对焦（再点上方「对焦」恢复自动）" : "对焦距离（滑动进入手动对焦）",
                    value: Binding(
                        get: { camera.manualFocusPosition },
                        set: { newVal in
                            camera.applyManualFocus(lensPosition: newVal)
                        }
                    ),
                    range: 0.0...1.0,
                    step: 0.02,
                    defaultValue: 0.5,
                    formatValue: { v in
                        if !camera.isManualFocus { return "AF 自动" }
                        return v > 0.94 ? "∞ 无限远" : (v < 0.08 ? "微距" : String(format: "%.2f", v))
                    },
                    onEditingEnded: nil
                )
                }
            }
        }
    }

    private func triggerShutter() {
        shutterFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            shutterFlash = false
        }
        let capturedRecipe = activeRecipe
        camera.capturePhoto { data, isRaw in
            Task { @MainActor in
                store.addFrame(data: data, isProRAW: isRaw, recipe: capturedRecipe)
            }
        }
    }
}

/// Real-time 60 FPS MTKView rendering camera frames directly through the 41-wavelength Metal compute pipeline.
struct LiveMetalViewfinder: UIViewRepresentable {
    let camera: CameraController
    let recipe: DevelopRecipe

    func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera, recipe: recipe)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = FilmEngine.shared.device
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.clearColor = MTLClearColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1.0)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.recipe = recipe
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let camera: CameraController
        var recipe: DevelopRecipe
        private let commandQueue: MTLCommandQueue?
        private var lastFrame: UInt64?
        private var nextPowerCheck: CFTimeInterval = 0
        private let available = DispatchSemaphore(value: 2)

        init(camera: CameraController, recipe: DevelopRecipe) {
            self.camera = camera
            self.recipe = recipe
            self.commandQueue = FilmEngine.shared.device?.makeCommandQueue()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let now = CACurrentMediaTime()
            if now >= nextPowerCheck {
                nextPowerCheck = now + 1
                let system = ProcessInfo.processInfo
                let fps = PreviewRate.target(thermal: system.thermalState, lowPower: system.isLowPowerModeEnabled,
                                             neural: recipe.post.nightDenoise > 0)
                if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
            }
            guard let frame = camera.previewFrame, frame.number != lastFrame,
                  available.wait(timeout: .now()) == .success else { return }
            guard let drawable = view.currentDrawable,
                  let cb = commandQueue?.makeCommandBuffer() else {
                available.signal()
                return
            }
            let pb = frame.pixel
            lastFrame = frame.number
            let limiter = available
            cb.addCompletedHandler { _ in
                withExtendedLifetime(pb) {}
                _ = limiter.signal()
            }

            FilmEngine.shared.renderLiveFrame(
                pixelBuffer: pb,
                to: drawable.texture,
                commandBuffer: cb,
                recipe: recipe
            )
            cb.present(drawable)
            cb.commit()
        }
    }
}

/// Quick live-shooting controls sheet (Presets, Film Gauge, Halation, Silver Grain, White Balance Kelvin, Print Paper).
private struct QuickDarkroomSheet: View {
    @Binding var recipe: DevelopRecipe
    @ObservedObject var store: LightTableStore
    @Environment(\.dismiss) private var dismiss

    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)

    private var currentStock: FilmStock {
        FilmPack.shared.film(id: recipe.filmId)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment:.leading,spacing:2) {
                        StyleStrengthSlider(value:$recipe.styleStrength)
                        Text("0 保留原图色调，100 应用完整配方。点击百分比可恢复满强度。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    // Favorite Darkroom Presets strip
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("配方 · 一键套用胶卷和调色设置")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(brass)
                            Spacer()
                            Button {
                                newPresetName = "\(currentStock.shortCode) 配方"
                                showSavePresetAlert = true
                            } label: {
                                Label("收藏当前", systemImage: "star.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(brass)
                            }
                            .buttonStyle(.plain)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.presets) { preset in
                                    Button {
                                        var selected = preset.recipe
                                        selected.aspectRatio = recipe.aspectRatio
                                        selected.post.originalAspect = false
                                        selected.post.spots = []
                                        recipe = selected
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(preset.name)
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(preset.guideText)
                                                .font(.caption2).foregroundStyle(.white.opacity(0.8))
                                                .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                                .frame(width:178,alignment:.leading)
                                            Text("\(FilmPack.shared.film(id: preset.recipe.filmId).shortCode) · \(preset.recipe.filmGauge.shortLabel)")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(.white.opacity(0.55))
                                        }
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(Color(white: 0.14))
                                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(brass.opacity(0.35), lineWidth: 1))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Physical Film Gauge selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("物理底片画幅（决定颗粒直径与光晕半径）")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.68))
                        HStack(spacing: 6) {
                            ForEach(FilmGauge.allCases) { gauge in
                                let active = recipe.filmGauge == gauge
                                Button {
                                    recipe.filmGauge = gauge
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    Text(gauge.displayName)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(active ? .black : .white.opacity(0.85))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(active ? brass : Color(white: 0.14)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    MechanicalDialView(
                        title: "色温白平衡",
                        value: $recipe.temperatureK,
                        range: 2500...10000,
                        step: 100,
                        defaultValue: 5500,
                        formatValue: { "\(Int($0)) K" }
                    )
                    MechanicalDialView(
                        title: "物理光学光晕",
                        value: $recipe.halation,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultHalation,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                    MechanicalDialView(
                        title: "银盐颗粒感",
                        value: $recipe.grain,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultGrain,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                    MechanicalDialView(
                        title: "CAM16 色域平滑压缩",
                        value: $recipe.gamutCompression,
                        range: 0.0...1.0,
                        step: 0.05,
                        defaultValue: 0.70,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )

                    Toggle(isOn: $recipe.showFilmBorder) {
                        Text("拍摄后默认附带胶片黑边齿孔相框")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .tint(brass)

                    let papers = FilmPack.shared.compatiblePapers(for: currentStock)
                    if !papers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("相纸 · 决定印出来的冷暖和明暗反差")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.68))

                            Text(FilmPack.shared.paper(id:recipe.paperId).guideText)
                                .font(.caption).foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(papers) { paper in
                                        let active = recipe.paperId == paper.id
                                        Button {
                                            recipe.paperId = paper.id
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        } label: {
                                            Text(paper.shortName)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(active ? .black : .white.opacity(0.85))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .fill(active ? brass : Color(white: 0.14))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
            .background(Color(red: 0.06, green: 0.06, blue: 0.07).ignoresSafeArea())
            .navigationTitle("实时配方与物理参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(brass)
                }
            }
            .alert("收藏暗房配方", isPresented: $showSavePresetAlert) {
                TextField("给配方起个名字", text: $newPresetName)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    store.savePreset(name: newPresetName, recipe: recipe)
                }
            }
        }
    }
}

/// Full catalog sheet displaying all 73 open-source physical film stocks with search & category filters.
struct FilmStockSheet: View {
    @Binding var activeRecipe: DevelopRecipe
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var filterCategory: FilmStock.Category? = nil

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)

    private var visibleCategories: [FilmStock.Category] {
        if let f = filterCategory { return [f] }
        return FilmStock.Category.allCases
    }

    private func filteredStocks(in cat: FilmStock.Category) -> [FilmStock] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return FilmPack.shared.films.filter { stock in
            guard stock.stockCategory == cat else { return false }
            if q.isEmpty { return true }
            return stock.name.lowercased().contains(q)
                || stock.shortCode.lowercased().contains(q)
                || stock.guideText.contains(q)
                || stock.id.lowercased().contains(q)
                || "\(stock.iso)".contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "全部 (\(FilmPack.shared.films.count))", cat: nil)
                        ForEach(FilmStock.Category.allCases, id: \.self) { cat in
                            let count = FilmPack.shared.films.filter { $0.stockCategory == cat }.count
                            if count > 0 {
                                categoryChip(title: "\(cat.displayName) \(count)", cat: cat)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(visibleCategories, id: \.self) { cat in
                            let stocks = filteredStocks(in: cat)
                            if !stocks.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(cat.displayName)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(brass)

                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                        ForEach(stocks) { stock in
                                            let selected = !activeRecipe.post.neutralBase && activeRecipe.filmId == stock.id
                                            Button {
                                                activeRecipe.selectFilm(stock)
                                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                dismiss()
                                            } label: {
                                                HStack(spacing: 10) {
                                                    FilmCartridge(stock: stock, width: 52)

                                                    VStack(alignment: .leading, spacing: 3) {
                                                        Text(stock.shortCode)
                                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(.white)
                                                            .lineLimit(1)
                                                        Text(stock.guideText)
                                                            .font(.system(size:11)).foregroundStyle(.white.opacity(0.8))
                                                            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                                        Text("ISO \(stock.iso) · \(stock.processTag)")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(.white.opacity(0.58))
                                                            .lineLimit(1)
                                                    }
                                                    Spacer(minLength: 0)
                                                }
                                                .padding(10)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .fill(selected ? Color(white: 0.18) : Color(white: 0.10))
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 10)
                                                                .strokeBorder(selected ? stock.accentColor : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                                                        )
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.06).ignoresSafeArea())
            .searchable(text: $searchText, prompt: "搜胶卷、ISO 或场景，如人像、暖黄、夜景")
            .navigationTitle("装载胶卷（\(FilmPack.shared.films.count) 款）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(brass)
                }
            }
        }
    }

    private func categoryChip(title: String, cat: FilmStock.Category?) -> some View {
        let active = filterCategory == cat
        return Button {
            filterCategory = cat
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? .black : .white.opacity(0.75))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(active ? brass : Color(white: 0.13))
                )
        }
        .buttonStyle(.plain)
    }
}

enum PreviewRate {
    static func target(thermal: ProcessInfo.ThermalState, lowPower: Bool, neural: Bool) -> Int {
        if thermal == .critical { return 15 }
        return lowPower || neural || thermal == .serious || thermal == .fair ? 30 : 60
    }
}

/// Bridges Apple Camera Control and hardware volume shutter buttons (.began half-press focus lock, .ended capture, .cancelled release).
private struct HardwareShutterBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onBegan: () -> Void
    let onEnded: () -> Void
    let onCancelled: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegan: onBegan, onEnded: onEnded, onCancelled: onCancelled)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        if #available(iOS 17.2, *) {
            let interaction = AVCaptureEventInteraction(
                primary: { event in
                    context.coordinator.handle(event)
                },
                secondary: { event in
                    context.coordinator.handle(event)
                }
            )
            interaction.isEnabled = isEnabled
            view.addInteraction(interaction)
            context.coordinator.interaction = interaction
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onEnded = onEnded
        context.coordinator.onCancelled = onCancelled
        if #available(iOS 17.2, *), let interaction = context.coordinator.interaction as? AVCaptureEventInteraction {
            interaction.isEnabled = isEnabled
        }
    }

    final class Coordinator {
        var onBegan: () -> Void
        var onEnded: () -> Void
        var onCancelled: () -> Void
        var interaction: AnyObject?

        init(onBegan: @escaping () -> Void, onEnded: @escaping () -> Void, onCancelled: @escaping () -> Void) {
            self.onBegan = onBegan
            self.onEnded = onEnded
            self.onCancelled = onCancelled
        }

        @available(iOS 17.2, *)
        func handle(_ event: AVCaptureEvent) {
            switch event.phase {
            case .began:
                onBegan()
            case .ended:
                onEnded()
            case .cancelled:
                onCancelled()
            @unknown default:
                break
            }
        }
    }
}
