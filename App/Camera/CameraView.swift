import AVFoundation
import MetalKit
import SwiftUI

/// Live 60 FPS Metal GPU film viewfinder + Leica/LUMI-inspired mechanical camera deck.
struct CameraView: View {
    @ObservedObject var store: LightTableStore
    @Binding var activeRecipe: DevelopRecipe
    var onOpenLightTable: () -> Void
    var onOpenFrame: (DarkroomFrame) -> Void

    private enum ManualDialKind: String, CaseIterable, Identifiable {
        case shutter = "快门"
        case iso = "ISO"
        case focus = "对焦"
        var id: String { rawValue }
    }

    @StateObject private var camera = CameraController()
    @State private var showStockSheet = false
    @State private var showQuickLab = false
    @State private var showGrid = true
    @State private var shutterFlash = false
    @State private var activeManualDial: ManualDialKind = .shutter

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)
    private let leicaRed = Color(red: 0.86, green: 0.22, blue: 0.18)

    private var currentStock: FilmStock {
        FilmPack.shared.film(id: activeRecipe.filmId)
    }

    private var viewfinderAspect: CGFloat {
        switch activeRecipe.aspectRatio {
        case .full35: return 2.0 / 3.0
        case .fourThree: return 3.0 / 4.0
        case .square6x6: return 1.0
        case .xpan: return 65.0 / 24.0
        }
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.048).ignoresSafeArea()

            VStack(spacing: 0) {
                topMechanicalBar
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 8)

                // Optical viewfinder stage
                ZStack {
                    Color.black

                    viewfinderStage
                        .aspectRatio(viewfinderAspect, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .overlay {
                            if shutterFlash {
                                Color.black.opacity(0.85)
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: shutterFlash)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8)

                // Lens selector + Film Gauge pill strip
                zoomAndGaugeBar
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                // Bottom mechanical control deck
                bottomDeck
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
        }
        .onAppear {
            camera.requestAndStart()
        }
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

    private var topMechanicalBar: some View {
        HStack(spacing: 6) {
            // Film Canister selector pill
            Button {
                showStockSheet = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(currentStock.accentColor)
                        .frame(width: 8, height: 8)
                    Text(currentStock.shortCode)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color(white: 0.12))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)

            // Aspect ratio cycle button
            Button {
                let all = FilmAspectRatio.allCases
                if let idx = all.firstIndex(of: activeRecipe.aspectRatio) {
                    activeRecipe.aspectRatio = all[(idx + 1) % all.count]
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            } label: {
                Text(activeRecipe.aspectRatio.rawValue)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13)))
            }
            .buttonStyle(.plain)

            // Manual Shutter/ISO/Focus mode toggle
            Button {
                camera.setManualMode(!camera.isManualMode)
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            } label: {
                Text(camera.isManualMode ? "M" : "A")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(camera.isManualMode ? .black : .white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(camera.isManualMode ? brass : Color(white: 0.13))
                    )
            }
            .buttonStyle(.plain)

            // ProRAW toggle (visible when iPhone Pro rear camera supports ProRAW)
            if camera.supportsProRAW {
                Button {
                    camera.useProRAW.toggle()
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                } label: {
                    Text("RAW")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(camera.useProRAW ? .black : .white.opacity(0.55))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(camera.useProRAW ? brass : Color(white: 0.13))
                        )
                }
                .buttonStyle(.plain)
            }

            // Quartz date imprint toggle
            Button {
                activeRecipe.showDateImprint.toggle()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(activeRecipe.showDateImprint ? Color(red: 1.0, green: 0.52, blue: 0.16) : .white.opacity(0.55))
                    .frame(width: 28, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13)))
            }
            .buttonStyle(.plain)

            // Grid overlay toggle
            Button {
                showGrid.toggle()
            } label: {
                Image(systemName: "grid")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(showGrid ? brass : .white.opacity(0.5))
                    .frame(width: 28, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13)))
            }
            .buttonStyle(.plain)

            // Flash toggle
            Button {
                camera.toggleFlash()
            } label: {
                Image(systemName: flashIconName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(camera.flashMode == .off ? .white.opacity(0.5) : brass)
                    .frame(width: 28, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13)))
            }
            .buttonStyle(.plain)
        }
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

                if showGrid {
                    ViewfinderGridOverlay()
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
                camera.focus(atNormalizedPoint: norm)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    private var zoomAndGaugeBar: some View {
        HStack(spacing: 8) {
            // Optical lens stops
            HStack(spacing: 6) {
                ForEach(camera.availableZoomStops, id: \.self) { stop in
                    let selected = abs(camera.zoomFactor - stop) < 0.08
                    Button {
                        camera.setZoom(displayFactor: stop)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Text(stop == floor(stop) ? "\(Int(stop))×" : String(format: "%.1f×", stop))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(selected ? .black : .white.opacity(0.75))
                            .frame(width: 34, height: 22)
                            .background(Capsule().fill(selected ? brass : Color(white: 0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 14).overlay(Color.white.opacity(0.2))

            // Film Gauge quick switcher (Half-Frame / 135 / 120 / 4x5)
            Button {
                let all = FilmGauge.allCases
                if let idx = all.firstIndex(of: activeRecipe.filmGauge) {
                    activeRecipe.filmGauge = all[(idx + 1) % all.count]
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            } label: {
                Text(activeRecipe.filmGauge.displayName)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(brass)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(white: 0.13)))
            }
            .buttonStyle(.plain)

            // Front / Rear camera switch button
            Button {
                camera.switchCamera()
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 30, height: 22)
                    .background(Capsule().fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)
        }
    }

    private var bottomDeck: some View {
        VStack(spacing: 10) {
            if camera.isManualMode {
                manualControlStrip
            } else {
                MechanicalDialView(
                    title: "曝光补偿 (EV)",
                    value: $activeRecipe.exposureEV,
                    range: -3.0...3.0,
                    step: 0.1,
                    defaultValue: 0.0,
                    formatValue: { v in String(format: "%+.1f EV", v) }
                )
            }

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

                // Center: Tactile Leica-style mechanical shutter release
                Button {
                    triggerShutter()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color(white: 0.78), Color(white: 0.32)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 3.5
                            )
                            .frame(width: 72, height: 72)

                        Circle()
                            .fill(camera.isCapturing ? leicaRed.opacity(0.6) : leicaRed)
                            .frame(width: 56, height: 56)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                            )
                            .shadow(color: leicaRed.opacity(0.4), radius: 8)
                    }
                }
                .buttonStyle(.plain)
                .disabled(camera.isCapturing)

                Spacer()

                // Right: Quick Darkroom Chemistry, Presets & Gauge drawer
                Button {
                    showQuickLab = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "dial.medium.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(brass)
                        Text("配方/微调")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(width: 56, height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(white: 0.12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
            }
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
                            case .shutter: return CameraController.formatShutter(log2Seconds: camera.manualShutterLog2)
                            case .iso: return "\(Int(camera.manualISO))"
                            case .focus: return camera.isManualFocus ? String(format: "%.2f", camera.manualFocusPosition) : "AF"
                            }
                        }()
                        HStack(spacing: 4) {
                            Text(kind.rawValue)
                            Text(subtitle)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(active ? .black : .white.opacity(0.78))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(active ? brass : Color(white: 0.13)))
                    }
                    .buttonStyle(.plain)
                }
            }

            switch activeManualDial {
            case .shutter:
                MechanicalDialView(
                    title: "手动快门速度",
                    value: Binding(
                        get: { camera.manualShutterLog2 },
                        set: { newVal in
                            camera.manualShutterLog2 = newVal
                            camera.applyManualExposure(iso: camera.manualISO, shutterLog2: newVal)
                        }
                    ),
                    range: camera.minShutterLog2...camera.maxShutterLog2,
                    step: 0.25,
                    defaultValue: -7.0,
                    formatValue: { CameraController.formatShutter(log2Seconds: $0) }
                )

            case .iso:
                MechanicalDialView(
                    title: "手动感光度 (ISO)",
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

/// Subtle ground-glass rule-of-thirds overlay for optical composition.
private struct ViewfinderGridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: w / 3, y: 0))
                path.addLine(to: CGPoint(x: w / 3, y: h))
                path.move(to: CGPoint(x: 2 * w / 3, y: 0))
                path.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                path.move(to: CGPoint(x: 0, y: h / 3))
                path.addLine(to: CGPoint(x: w, y: h / 3))
                path.move(to: CGPoint(x: 0, y: 2 * h / 3))
                path.addLine(to: CGPoint(x: w, y: 2 * h / 3))
            }
            .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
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

        init(camera: CameraController, recipe: DevelopRecipe) {
            self.camera = camera
            self.recipe = recipe
            self.commandQueue = FilmEngine.shared.device?.makeCommandQueue()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pb = camera.latestPixelBuffer,
                  let drawable = view.currentDrawable,
                  let cb = commandQueue?.makeCommandBuffer() else { return }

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
                    // Favorite Darkroom Presets strip
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("暗房配方收藏夹")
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
                                        recipe = preset.recipe
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(preset.name)
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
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
                            Text("放大机印相纸")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.68))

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
                                            let selected = activeRecipe.filmId == stock.id
                                            Button {
                                                activeRecipe.selectFilm(stock)
                                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                dismiss()
                                            } label: {
                                                HStack(spacing: 10) {
                                                    RoundedRectangle(cornerRadius: 3)
                                                        .fill(stock.accentColor)
                                                        .frame(width: 6, height: 44)

                                                    VStack(alignment: .leading, spacing: 3) {
                                                        Text(stock.shortCode)
                                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(.white)
                                                            .lineLimit(1)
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
            .searchable(text: $searchText, prompt: "搜索胶卷名称或 ISO（如 Portra、Eterna、Velvia）")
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
