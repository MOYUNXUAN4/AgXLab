import SwiftUI
import UIKit

/// Full non-destructive spectral darkroom enlarger with native 16-bit float ProRAW pipeline,
/// pinch-to-zoom loupe, press-to-compare, custom recipe presets, film borders, and 16-bit TIFF export.
struct DarkroomEditorView: View {
    let frame: DarkroomFrame
    @ObservedObject var store: LightTableStore
    @Environment(\.dismiss) private var dismiss

    private enum ToolTab: String, CaseIterable, Identifiable {
        case film = "胶卷"
        case style = "风格化"
        case light = "光线"
        case presets = "配方"
        case paper = "相纸"
        case enlarger = "放大机"
        case curve = "曲线"
        case mixer = "混色"
        case grading = "分级"
        case effects = "效果"
        case detail = "细节"
        case mask = "蒙版"
        case clone = "仿制"
        case geometry = "几何"
        case optics = "光学"
        case frame = "画幅"

        var id: String { rawValue }
    }

    @State private var recipe: DevelopRecipe
    @State private var selectedTab: ToolTab = .film
    @State private var pickingSource = false
    @State private var undo: [DevelopRecipe] = []
    @State private var redo: [DevelopRecipe] = []
    @State private var restoring = false
    @State private var lastChange = Date.distantPast
    @AppStorage("editor.histogram") private var histogram = true
    private var editingMask: Bool { selectedTab == .mask && recipe.post.maskMode != 0 }
    @State private var showAllStocksSheet = false
    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""

    @State private var decodedSource: DecodedSourceTexture?
    @State private var originalPreview: UIImage?
    @State private var developedPreview: UIImage?
    @State private var isComparingOriginal = false
    @State private var renderTask: Task<Void, Never>?

    // Loupe pinch-zoom & pan state
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    // Export state
    @State private var isExporting = false
    @State private var toastMessage: String?
    @State private var shareItems: [Any]?

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)

    init(frame: DarkroomFrame, store: LightTableStore) {
        self.frame = frame
        self.store = store
        self._recipe = State(initialValue: frame.recipe)
    }

    private var currentStock: FilmStock {
        FilmPack.shared.film(id: recipe.filmId)
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.05).ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                // Main backlit enlarger preview stage
                ZStack {
                    Color.black.opacity(0.6)

                    if let img = (isComparingOriginal ? originalPreview : developedPreview) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .overlay {
                                if editingMask && !isComparingOriginal {
                                    MaskHandles(post: $recipe.post)
                                } else if selectedTab == .clone && !isComparingOriginal {
                                    CloneHandles(post:$recipe.post,pickingSource:pickingSource)
                                }
                            }
                            .scaleEffect(zoomScale)
                            .offset(panOffset)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { val in
                                        zoomScale = max(1.0, min(6.0, lastZoomScale * val))
                                    }
                                    .onEnded { _ in
                                        lastZoomScale = zoomScale
                                        if zoomScale <= 1.02 {
                                            withAnimation(.spring(duration: 0.25)) {
                                                zoomScale = 1.0
                                                lastZoomScale = 1.0
                                                panOffset = .zero
                                                lastPanOffset = .zero
                                            }
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture()
                                    .onChanged { val in
                                        guard zoomScale > 1.05 else { return }
                                        panOffset = CGSize(
                                            width: lastPanOffset.width + val.translation.width,
                                            height: lastPanOffset.height + val.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        lastPanOffset = panOffset
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.spring(duration: 0.25)) {
                                    if zoomScale > 1.1 {
                                        zoomScale = 1.0
                                        lastZoomScale = 1.0
                                        panOffset = .zero
                                        lastPanOffset = .zero
                                    } else {
                                        zoomScale = 2.5
                                        lastZoomScale = 2.5
                                    }
                                }
                            }
                            .onLongPressGesture(minimumDuration: 0.15, pressing: { pressing in
                                isComparingOriginal = !editingMask && selectedTab != .clone && pressing
                            }, perform: {})
                    } else {
                        ProgressView()
                            .tint(brass)
                    }

                    // Overlay HUD badges
                    VStack {
                        HStack(spacing: 6) {
                            Text(isComparingOriginal ? "原片对比" : recipe.post.neutralBase ? "中性" : currentStock.shortCode)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(isComparingOriginal ? .black : brass)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(isComparingOriginal ? brass : Color.black.opacity(0.68))
                                )

                            if decodedSource?.isLinearFloat == true {
                                Text("16-BIT FLOAT RAW")
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color(red: 0.35, green: 0.85, blue: 0.65)))
                            } else if frame.isProRAW {
                                Text("PRO RAW")
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.white.opacity(0.16)))
                            }

                            Spacer()
                            if zoomScale > 1.05 {
                                Text(String(format: "%.1f× 放大镜", zoomScale))
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.68)))
                            } else {
                                Text(selectedTab == .clone ? "拖动定位仿制点" : editingMask ? "拖动定位蒙版" : "长按画面对比原图")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.45)))
                            }
                        }
                        .padding(12)
                        Spacer()
                        if histogram, let image = developedPreview, !editingMask && selectedTab != .clone && !isComparingOriginal {
                            PreviewHistogram(image:image).frame(maxWidth:.infinity,alignment:.leading).padding(10)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Darkroom enlarger console
                VStack(spacing: 5) {
                    toolTabsBar
                    toolControlsPanel
                        .frame(height: 202)
                }
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(
                    Color(red: 0.065, green: 0.065, blue: 0.075)
                        .overlay(Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1), alignment: .top)
                )
            }

            if isExporting {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(spacing: 10) {
                    ProgressView().tint(brass)
                    Text("正在全分辨率物理冲洗…")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12)))
            }

            if let toast = toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(brass))
                        .padding(.bottom, 244)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            loadSourceAndRender()
        }
        .onChange(of: selectedTab) { old, new in
            lastChange = .distantPast
            if old == .mask || new == .mask || old == .clone || new == .clone {
                zoomScale = 1
                lastZoomScale = 1
                panOffset = .zero
                lastPanOffset = .zero
                schedulePreviewRender(for: recipe)
            }
        }
        .onChange(of: recipe) { old, newRecipe in
            if restoring {
                restoring = false
            } else {
                let now = Date()
                if now.timeIntervalSince(lastChange) > 0.35 || undo.isEmpty {
                    undo.append(old)
                    if undo.count > 80 { undo.removeFirst() }
                }
                lastChange = now
                redo.removeAll()
            }
            schedulePreviewRender(for: newRecipe)
        }
        .onDisappear {
            renderTask?.cancel()
            store.updateRecipe(for: frame.id, recipe: recipe)
        }
        .sheet(isPresented: $showAllStocksSheet) {
            FilmStockSheet(activeRecipe: $recipe)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
            get: { shareItems != nil },
            set: { if !$0 { shareItems = nil } }
        )) {
            if let items = shareItems {
                ShareSheet(items: items)
            }
        }
        .alert("收藏当前暗房配方", isPresented: $showSavePresetAlert) {
            TextField("输入配方名称（如 夜景 800T）", text: $newPresetName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                store.savePreset(name: newPresetName, recipe: recipe)
                showToast("已收藏到暗房配方库")
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                store.updateRecipe(for: frame.id, recipe: recipe)
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("灯箱")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 0) {
                Button {
                    if let previous = undo.popLast() {
                        restoring = true
                        lastChange = .distantPast
                        redo.append(recipe)
                        recipe = previous
                    }
                } label: { Image(systemName:"arrow.uturn.backward").frame(width:40,height:36) }
                .disabled(undo.isEmpty).accessibilityLabel("撤销")
                Button {
                    if let next = redo.popLast() {
                        restoring = true
                        lastChange = .distantPast
                        undo.append(recipe)
                        recipe = next
                    }
                } label: { Image(systemName:"arrow.uturn.forward").frame(width:40,height:36) }
                .disabled(redo.isEmpty).accessibilityLabel("重做")
                Button { histogram.toggle() } label: {
                    Image(systemName:"chart.bar.fill").frame(width:40,height:36)
                        .foregroundStyle(histogram ? brass : .gray)
                }.accessibilityLabel("RGB 直方图")
            }.tint(.white)

            Spacer()

            Menu {
                Button {
                    exportToPhotos()
                } label: {
                    Label("保存全分辨率成片到相册", systemImage: "square.and.arrow.down")
                }
                Button {
                    shareFullResJPEG()
                } label: {
                    Label("分享全分辨率 JPEG", systemImage: "square.and.arrow.up")
                }
                Button {
                    exportTIFF16()
                } label: {
                    Label("导出 16-bit 无损归档 TIFF", systemImage: "doc.richtext")
                }
                Divider()
                Button {
                    newPresetName = "\(currentStock.shortCode) 配方"
                    showSavePresetAlert = true
                } label: {
                    Label("收藏当前暗房配方", systemImage: "star")
                }
                Button(role: .destructive) {
                    recipe = DevelopRecipe.defaults(for: currentStock)
                } label: {
                    Label("重置当前暗房配方", systemImage: "arrow.counterclockwise")
                }
            } label: {
                HStack(spacing: 5) {
                    Text("导出")
                        .font(.system(size: 12, weight: .bold))
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(brass))
            }
        }
    }

    private var toolTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ToolTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        selectedTab = tab
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(active ? .black : .white.opacity(0.72))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(active ? brass : Color.white.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    @ViewBuilder
    private var toolControlsPanel: some View {
        switch selectedTab {
        case .clone:
            ScrollView {
                VStack(spacing: 6) {
                    toolGuide("用附近干净的区域覆盖瑕疵。先定位要修的位置，再选取用于覆盖的区域。")
                        .padding(.horizontal, 16)
                    CloneControls(post: $recipe.post, pickingSource: $pickingSource)
                }
            }
        case .style:
            ScrollView {
                VStack(spacing: 10) {
                    toolGuide("调节冲印与调色效果的整体浓淡。0% 保留构图和仿制修复，100% 使用当前配方的完整效果。")
                    StyleStrengthSlider(value: $recipe.styleStrength)
                    HStack(spacing: 6) {
                        ForEach([25, 50, 75, 100], id: \.self) { strength in
                            let active = recipe.styleStrength == Float(strength)
                            Button {
                                recipe.styleStrength = Float(strength)
                            } label: {
                                Text("\(strength)%")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(active ? .black : .white.opacity(0.82))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(active ? brass : Color(white: 0.13)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
        case .presets:
            VStack(spacing: 10) {
                HStack {
                    Text("我的暗房配方收藏（\(store.presets.count)）")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Button {
                        newPresetName = "\(currentStock.shortCode) 配方"
                        showSavePresetAlert = true
                    } label: {
                        Label("收藏当前参数", systemImage: "plus.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(brass)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                ScrollView {
                    LazyVStack(spacing: 8) {
                        toolGuide("配方保存胶卷、相纸和当前编辑参数。点按收藏即可将整套设置应用到这张照片。")
                        ForEach(store.presets) { preset in
                            let stock = FilmPack.shared.film(id: preset.recipe.filmId)
                            HStack(spacing: 8) {
                                Button {
                                    recipe = preset.recipe
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                } label: {
                                    HStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(stock.accentColor)
                                            .frame(width: 4, height: 34)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(preset.name)
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            toolGuide(preset.guideText)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.deletePreset(id: preset.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.white.opacity(0.35))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(white: 0.12))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }

        case .film:
            ScrollView {
                VStack(spacing: 8) {
                    Toggle("中性底色 · 跳过胶卷和印相", isOn: $recipe.post.neutralBase)
                        .font(.caption)
                        .tint(brass)
                        .padding(.horizontal, 14)
                    HStack {
                        Text("当前：\(currentStock.name)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                        Spacer()
                        Button {
                            showAllStocksSheet = true
                        } label: {
                            Label("搜索全部 \(FilmPack.shared.films.count) 款", systemImage: "magnifyingglass")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(brass)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    toolGuide(recipe.post.neutralBase ? "保留原始色彩，选择下方胶卷可重新启用胶片效果。" : currentStock.guideText)
                        .padding(.horizontal, 14)

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(FilmStock.Category.allCases, id: \.self) { cat in
                            let stocks = FilmPack.shared.films.filter { $0.stockCategory == cat }
                            if !stocks.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(cat.displayName)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.5))
                                        .padding(.horizontal, 14)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(stocks) { stock in
                                                let selected = !recipe.post.neutralBase && recipe.filmId == stock.id
                                                Button {
                                                    recipe.selectFilm(stock)
                                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                } label: {
                                                    VStack(alignment: .leading, spacing: 4) {
                                                        RoundedRectangle(cornerRadius: 2)
                                                            .fill(stock.accentColor)
                                                            .frame(height: 4)
                                                        Text(stock.shortCode)
                                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(.white)
                                                            .lineLimit(1)
                                                        Text("ISO \(stock.iso)")
                                                            .font(.system(size: 9, design: .monospaced))
                                                            .foregroundStyle(.white.opacity(0.55))
                                                    }
                                                    .frame(width: 98, alignment: .leading)
                                                    .padding(8)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .fill(selected ? Color(white: 0.20) : Color(white: 0.11))
                                                            .overlay(
                                                                RoundedRectangle(cornerRadius: 8)
                                                                    .strokeBorder(selected ? stock.accentColor : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                                                            )
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel(stock.name)
                                                .accessibilityHint(stock.guideText)
                                                .accessibilityAddTraits(selected ? .isSelected : [])
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

        case .paper:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let papers = FilmPack.shared.compatiblePapers(for: currentStock)
                    toolGuide("相纸改变成片的冷暖和明暗反差。印相曝光越高，负片印出的照片越暗。")
                        .padding(.horizontal, 16)
                    if recipe.post.neutralBase {
                        enableFilmButton
                    } else if currentStock.isSlide {
                        Text("反转片可直接在灯箱上观看。请选择负片胶卷来体验相纸印相。")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 16)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(papers) { paper in
                                    let active = recipe.paperId == paper.id
                                    Button {
                                        recipe.paperId = paper.id
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    } label: {
                                        Text(paper.shortName)
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(active ? .black : .white.opacity(0.85))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(active ? brass : Color(white: 0.13))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(paper.guideText)
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        if let paper = papers.first(where: { $0.id == recipe.paperId }) {
                            toolGuide(paper.guideText)
                                .padding(.horizontal, 16)
                        }
                    }

                    if !recipe.post.neutralBase && !currentStock.isSlide {
                    VStack(spacing: 12) {
                        MechanicalDialView(
                            title: "印相曝光时间",
                            value: $recipe.printExposureEV,
                            range: -1.5...1.5,
                            step: 0.05,
                            defaultValue: 0.0,
                            formatValue: { String(format: "%+.2f EV", $0) }
                        )
                        MechanicalDialView(
                            title: "相纸反差号数",
                            value: $recipe.paperContrast,
                            range: 0.70...1.40,
                            step: 0.02,
                            defaultValue: 1.00,
                            formatValue: { String(format: "%.2f", $0) }
                        )
                    }
                    .padding(.horizontal, 16)
                    }
                }
            }

        case .light, .curve, .mixer, .grading, .effects, .detail, .geometry, .mask:
            VStack(spacing: 0) {
                if selectedTab == .mask { LayerStrip(post: $recipe.post) }
                GradingPanel(section: selectedTab.rawValue, recipe: $recipe)
            }

        case .enlarger:
            ScrollView {
                VStack(spacing: 12) {
                    if recipe.post.neutralBase {
                        enableFilmButton
                    } else if currentStock.isSlide || currentStock.isBW {
                        toolGuide("彩色放大机用于彩色负片印相。请在「胶卷」中选择彩色负片，再调整滤镜。")
                    } else {
                    toolGuide("放大机用有色滤镜调节印相偏色。青与红、品红与绿、黄与蓝互补。一次只动一项，观察白色物体是否自然。")
                    MechanicalDialView(
                        title: "青色二向色滤镜 (C)",
                        value: $recipe.enlargerCyan,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f C", $0) },
                        accentColor: Color(red: 0.20, green: 0.78, blue: 0.92)
                    )
                    MechanicalDialView(
                        title: "品红二向色滤镜 (M)",
                        value: $recipe.enlargerMagenta,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f M", $0) },
                        accentColor: Color(red: 0.92, green: 0.30, blue: 0.68)
                    )
                    MechanicalDialView(
                        title: "黄色二向色滤镜 (Y)",
                        value: $recipe.enlargerYellow,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f Y", $0) },
                        accentColor: Color(red: 0.96, green: 0.84, blue: 0.20)
                    )
                    }
                }
                .padding(.horizontal, 16)
            }

        case .optics:
            ScrollView {
                VStack(spacing: 12) {
                    toolGuide("颗粒改变质感，光晕让亮边微微发光。底片尺寸会改变颗粒与光晕的尺度。")
                    // Physical film gauge selector directly above grain/halation
                    HStack(spacing: 6) {
                        ForEach(FilmGauge.allCases) { gauge in
                            let active = recipe.filmGauge == gauge
                            Button {
                                recipe.filmGauge = gauge
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                Text(gauge.displayName)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(active ? .black : .white.opacity(0.82))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(active ? brass : Color(white: 0.13)))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    MechanicalDialView(
                        title: "物理光学光晕 (Halation)",
                        value: $recipe.halation,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultHalation,
                        formatValue: { String(format: "%.0f%%", $0 * 100) },
                        accentColor: Color(red: 0.95, green: 0.32, blue: 0.20)
                    )
                    MechanicalDialView(
                        title: "物理银盐颗粒 (Grain)",
                        value: $recipe.grain,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultGrain,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                    MechanicalDialView(
                        title: "DIR 化学耦合剂",
                        value: $recipe.dirCoupler,
                        range: 0.0...1.5,
                        step: 0.05,
                        defaultValue: currentStock.isBW ? 0 : 0.7,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                    MechanicalDialView(
                        title: "CAM16 感知色域压缩",
                        value: $recipe.gamutCompression,
                        range: 0.0...1.0,
                        step: 0.05,
                        defaultValue: 0.70,
                        formatValue: { String(format: "%.0f%%", $0 * 100) },
                        accentColor: Color(red: 0.35, green: 0.85, blue: 0.65)
                    )
                }
                .padding(.horizontal, 16)
            }

        case .frame:
            ScrollView {
                VStack(spacing: 12) {
                    toolGuide("保留拍摄比例，或选择新的裁切比例。胶片边框和日期可分别开启。")
                    Toggle("保留原图比例", isOn: $recipe.post.originalAspect)
                        .font(.caption)
                        .tint(brass)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(FilmAspectRatio.allCases) { ratio in
                            let active = !recipe.post.originalAspect && recipe.aspectRatio == ratio
                            Button {
                                recipe.post.originalAspect = false
                                recipe.aspectRatio = ratio
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                Text(ratio.rawValue)
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(active ? .black : .white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(active ? brass : Color(white: 0.13))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Toggle(isOn: $recipe.showFilmBorder) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("复古胶片黑边齿孔相框")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            Text(recipe.filmGauge.hasSprockets ? "带 35mm 齿孔与琥珀色卷号片边喷码" : "带 120 / 4×5 中大画幅无齿孔复古黑边喷码")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .tint(brass)

                    Toggle(isOn: $recipe.showDateImprint) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("石英日期后背印记")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            Text("右下角显示年、月、日。缺少拍摄时间时使用导入日期。")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .tint(Color(red: 1.0, green: 0.50, blue: 0.15))
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
        }
    }

    private var enableFilmButton: some View {
        Button("中性底色已跳过印相，点此启用胶卷") { recipe.post.neutralBase = false }
            .font(.caption).foregroundStyle(brass).padding(.horizontal,16)
    }

    private func toolGuide(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.66))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadSourceAndRender() {
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        let frameCode = frame.frameCode
        let capturedAt = frame.capturedAt
        Task.detached(priority: .userInitiated) {
            if let source = FilmEngine.shared.loadSourceTexture(url: url, maxDimension: 1400) {
                let dev = renderPreviewSync(source: source, recipe: currentRecipe, frameCode: frameCode, date: capturedAt)
                await MainActor.run {
                    self.decodedSource = source
                    self.originalPreview = source.previewUIImage
                    self.developedPreview = dev
                    if self.recipe != currentRecipe || self.selectedTab == .mask || self.selectedTab == .clone { self.schedulePreviewRender(for: self.recipe) }
                }
            }
        }
    }

    private func schedulePreviewRender(for newRecipe: DevelopRecipe) {
        renderTask?.cancel()
        var preview = newRecipe
        if selectedTab == .mask || selectedTab == .clone {
            preview.showFilmBorder = false
            preview.showDateImprint = false
        }
        let snapshot = preview
        guard let source = decodedSource else { return }
        let frameCode = frame.frameCode
        let date = frame.capturedAt
        renderTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 35_000_000)
            if Task.isCancelled { return }
            let dev = renderPreviewSync(source: source, recipe: snapshot, frameCode: frameCode, date: date)
            if Task.isCancelled { return }
            await MainActor.run {
                if !Task.isCancelled { self.developedPreview = dev }
            }
        }
    }

    private nonisolated func renderPreviewSync(source: DecodedSourceTexture, recipe: DevelopRecipe, frameCode: String, date: Date) -> UIImage? {
        guard let img = FilmEngine.shared.developTexture(source, recipe: recipe, maxDimension: 1400, applyCrop: true) else {
            return nil
        }
        return ContactSheetRenderer.applyFinishing(to: img, recipe: recipe, frameCode: frameCode, capturedAt: date)
    }

    private func exportToPhotos() {
        isExporting = true
        store.updateRecipe(for: frame.id, recipe: recipe)
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        let frameCode = frame.frameCode
        let capturedAt = frame.capturedAt
        Task {
            let fullImage: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let img = FilmEngine.shared.developFile(url: url, recipe: currentRecipe, maxDimension: nil, applyCrop: true) else {
                    return nil
                }
                return ContactSheetRenderer.applyFinishing(to: img, recipe: currentRecipe, frameCode: frameCode, capturedAt: capturedAt)
            }.value
            if let fullImage {
                do {
                    try await store.saveToPhotoLibrary(fullImage)
                    showToast("已保存全分辨率成片到相册")
                } catch {
                    showToast("请先授予相册写入权限")
                }
            }
            isExporting = false
        }
    }

    private func shareFullResJPEG() {
        isExporting = true
        store.updateRecipe(for: frame.id, recipe: recipe)
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        let frameCode = frame.frameCode
        let capturedAt = frame.capturedAt
        Task {
            let fullImage: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let img = FilmEngine.shared.developFile(url: url, recipe: currentRecipe, maxDimension: nil, applyCrop: true) else {
                    return nil
                }
                return ContactSheetRenderer.applyFinishing(to: img, recipe: currentRecipe, frameCode: frameCode, capturedAt: capturedAt)
            }.value
            isExporting = false
            if let fullImage, let data = fullImage.jpegData(compressionQuality:0.96) {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("AgXLab_\(frame.frameCode).jpg")
                do {
                    try data.write(to:file,options:.atomic)
                    shareItems = [file]
                } catch { showToast("无法写入 JPEG") }
            } else { showToast("无法导出 JPEG") }
        }
    }

    private func exportTIFF16() {
        isExporting = true
        store.updateRecipe(for: frame.id, recipe: recipe)
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        Task {
            let tiffData: Data? = await Task.detached(priority: .userInitiated) {
                FilmEngine.shared.exportTIFF16(url: url, recipe: currentRecipe)
            }.value
            isExporting = false
            if let tiffData {
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AgXLab_\(frame.frameCode)_\(currentStock.id).tiff")
                do {
                    try tiffData.write(to: tmp, options: .atomic)
                    shareItems = [tmp]
                } catch { showToast("无法写入 TIFF") }
            } else {
                showToast("16-bit TIFF 导出不可用")
            }
        }
    }

    private func showToast(_ msg: String) {
        withAnimation { toastMessage = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toastMessage = nil }
        }
    }
}
