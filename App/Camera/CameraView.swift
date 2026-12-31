import AVFoundation
import MetalKit
import SwiftUI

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
    @AppStorage("finder.grid") private var showGrid = true
    @AppStorage("finder.body") private var style: CameraBodyStyle = .hasselblad
    @AppStorage("finder.reverse") private var reverse = true
    @AppStorage("finder.landscape") private var landscape = false
    private var mirrored: Bool { style.waist && reverse && camera.cameraPosition == .back }
    @State private var shutterFlash = false
    @State private var activeManualDial: ManualDialKind = .shutter

    private var brass: Color { style.accent }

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
                finder
                zoomAndGaugeBar
                // Bottom mechanical control deck
                bottomDeck
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
        }
        .onAppear {
            style.apply(to: &activeRecipe, landscape: landscape)
            camera.requestAndStart()
        }
        .onChange(of: activeRecipe.aspectRatio) { _, _ in checkFormat() }
        .onChange(of: activeRecipe.filmGauge) { _, _ in checkFormat() }
        .tint(brass)
        .onChange(of: style) { _, next in
            next.apply(to: &activeRecipe, landscape: landscape)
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

    private func checkFormat() {
        var expected = activeRecipe
        style.apply(to: &expected, landscape: landscape)
        if expected != activeRecipe { style = .custom }
    }

    private var finder: some View {
        GeometryReader { geo in
            let d: CGFloat = style.waist ? 19 : 8
            let w = max(1, min(geo.size.width-2*d, (geo.size.height-2*d)*viewfinderAspect))
            let h = w / viewfinderAspect
            ZStack {
                FinderHousing(style: style, inset: d)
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
                ForEach(CameraBodyStyle.allCases) { item in
                    Button {
                        style = item
                        item.apply(to: &activeRecipe, landscape: landscape)
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                    } label: {
                        Label(item.name, systemImage: style == item ? "checkmark" : "camera")
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Capsule().fill(brass).frame(width: 3, height: 31)
                    VStack(alignment:.leading,spacing:2) {
                        Text(style.name).font(.system(size:18,weight:.bold,design:style == .hasselblad ? .serif : .default))
                        Text("\(activeRecipe.filmGauge.shortLabel)  ·  \(activeRecipe.aspectRatio.rawValue)  \(style.waist ? "腰平" : "眼平")")
                            .font(.system(size:10,weight:.medium,design:.monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName:"chevron.down").font(.caption2)
                }
                .frame(minHeight:48)
            }.accessibilityLabel("切换机身，\(style.name)")
            Spacer(minLength:0)
            Button { showStockSheet = true } label: {
                HStack(spacing:5) {
                    RoundedRectangle(cornerRadius:1).fill(currentStock.accentColor).frame(width:6,height:18)
                    Text(activeRecipe.post.neutralBase ? "中性" : currentStock.shortCode).font(.system(size:12,weight:.bold,design:.monospaced))
                }
                .padding(7).background(.black.opacity(0.5),in:RoundedRectangle(cornerRadius:4))
                .frame(minHeight:44)
            }.accessibilityLabel("更换胶卷，\(currentStock.name)")
            settingsMenu
        }
        .lineLimit(1).minimumScaleFactor(0.68)
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal,14).padding(.vertical,4)
    }

    private var settingsMenu: some View {
        Menu {
            Section("取景") {
                Toggle("构图网格",isOn:$showGrid)
                if style.waist {
                    Toggle("后置腰平左右反像（仅预览）",isOn:$reverse)
                }
                Menu("自由画幅") {
                    ForEach(FilmAspectRatio.allCases) { ratio in
                        Button(ratio.rawValue) {
                            style = .custom
                            activeRecipe.aspectRatio = ratio
                        }
                    }
                }
                Menu("自由底片规格") {
                    ForEach(FilmGauge.allCases) { gauge in
                        Button(gauge.displayName) {
                            style = .custom
                            activeRecipe.filmGauge = gauge
                        }
                    }
                }
            }
            Section("拍摄") {
                if camera.supportsProRAW { Toggle("Apple ProRAW",isOn:$camera.useProRAW) }
                Button { camera.toggleFlash() } label: {
                    Label("闪光灯 · " + (camera.flashMode == .off ? "关闭" : camera.flashMode == .auto ? "自动" : "开启"),systemImage:flashIconName)
                }
                Toggle("日期印记",isOn:$activeRecipe.showDateImprint)
                Toggle("胶片黑边",isOn:$activeRecipe.showFilmBorder)
            }
        } label: {
            Image(systemName:"slider.horizontal.3").frame(width:40,height:44)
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
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                }

                if !camera.permissionDenied {
                    FinderGlass(bodyStyle: style, showGrid: showGrid)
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
                camera.focus(atNormalizedPoint: norm, aspect: activeRecipe.aspectRatio, reversed: mirrored)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    private var zoomAndGaugeBar: some View {
        HStack(spacing: 2) {
            Button { camera.setManualMode(!camera.isManualMode) } label: {
                Text(camera.isManualMode ? "M" : "A").font(.headline)
                    .foregroundStyle(brass).frame(width:38,height:44)
            }.accessibilityLabel(camera.isManualMode ? "手动曝光" : "自动曝光")
            if style == .rb67 {
                Button {
                    landscape.toggle()
                    style.apply(to:&activeRecipe,landscape:landscape)
                    UIImpactFeedbackGenerator(style:.rigid).impactOccurred()
                } label: {
                    Image(systemName:"rotate.right").frame(width:40,height:44)
                }.accessibilityLabel("旋转后背，\(activeRecipe.aspectRatio.rawValue)")
            } else if style.waist && camera.cameraPosition == .back {
                Button { reverse.toggle() } label: {
                    Image(systemName:"arrow.left.and.right")
                        .foregroundStyle(reverse ? brass : .white).frame(width:40,height:44)
                }.accessibilityLabel(reverse ? "关闭左右反像" : "开启左右反像")
            }
            Spacer(minLength:0)
            ForEach(camera.availableZoomStops, id:\.self) { stop in
                let selected = abs(camera.zoomFactor - stop) < 0.08
                Button {
                    camera.setZoom(displayFactor:stop)
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(String(format:"%g×",Double(stop)))
                        .font(.system(size:12,weight:.semibold,design:.monospaced))
                        .foregroundStyle(selected ? brass : .white.opacity(0.74))
                        .frame(minWidth:30,maxWidth:42,minHeight:44)
                        .overlay(alignment:.bottom) {
                            if selected { Capsule().fill(brass).frame(width:16,height:2).padding(.bottom,8) }
                        }
                }
            }
            Spacer(minLength:0)
            if camera.supportsProRAW {
                Button { camera.useProRAW.toggle() } label: {
                    Text("RAW").font(.system(size:11,weight:.heavy))
                        .foregroundStyle(camera.useProRAW ? brass : .gray)
                        .frame(width:37,height:44)
                }
            }
            Button { camera.switchCamera() } label: {
                Image(systemName:"arrow.triangle.2.circlepath.camera").frame(width:42,height:44)
            }.accessibilityLabel("切换前后镜头")
        }
        .padding(.horizontal,8).buttonStyle(.plain)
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
                    formatValue: { v in String(format: "%+.1f EV", v) }, accentColor: brass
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

                Button { triggerShutter() } label: {
                    ReleaseButtonFace(style: style, busy: camera.isCapturing)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("拍照")
                .disabled(camera.isCapturing || camera.permissionDenied)

                Spacer()

                // Right: Quick Darkroom Chemistry, Presets & Gauge drawer
                Button {
                    showQuickLab = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "dial.medium.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(brass)
                        Text(activeRecipe.styleStrength == 100 ? "配方" : "配方 \(Int(activeRecipe.styleStrength))%")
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
                    VStack(alignment:.leading,spacing:2) {
                        StyleStrengthSlider(value:$recipe.styleStrength)
                        Text("0 保留原图色调，100 应用完整配方。点击百分比可恢复满强度。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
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
                                        var selected = preset.recipe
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
