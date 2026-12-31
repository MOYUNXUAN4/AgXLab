import SwiftUI
import UIKit

/// Full non-destructive spectral darkroom enlarger with pinch-to-zoom loupe, press-to-compare, and 16-bit TIFF export.
struct DarkroomEditorView: View {
    let frame: DarkroomFrame
    @ObservedObject var store: LightTableStore
    @Environment(\.dismiss) private var dismiss

    private enum ToolTab: String, CaseIterable, Identifiable {
        case film = "Film"
        case paper = "Paper"
        case light = "Light"
        case enlarger = "CMY"
        case optics = "Optics"
        case frame = "Frame"

        var id: String { rawValue }
    }

    @State private var recipe: DevelopRecipe
    @State private var selectedTab: ToolTab = .film
    @State private var sourceCGImage: CGImage?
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
                                isComparingOriginal = pressing
                            }, perform: {})
                    } else {
                        ProgressView()
                            .tint(brass)
                    }

                    // Overlay HUD badges
                    VStack {
                        HStack {
                            Text(isComparingOriginal ? "ORIGINAL" : "\(currentStock.shortCode)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(1.3)
                                .foregroundStyle(isComparingOriginal ? .black : brass)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(isComparingOriginal ? brass : Color.black.opacity(0.68))
                                )

                            if frame.isProRAW {
                                Text("PRO RAW")
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.white.opacity(0.16)))
                            }
                            Spacer()
                            if zoomScale > 1.05 {
                                Text(String(format: "%.1f× LOUPE", zoomScale))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.68)))
                            }
                        }
                        .padding(12)
                        Spacer()
                    }
                }
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Darkroom enlarger console
                VStack(spacing: 10) {
                    toolTabsBar
                    toolControlsPanel
                        .frame(height: 185)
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
                    Text("Developing Full Resolution…")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12)))
            }

            if let toast = toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(brass))
                        .padding(.bottom, 240)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            loadSourceAndRender()
        }
        .onChange(of: recipe) { _, newRecipe in
            schedulePreviewRender(for: newRecipe)
        }
        .onDisappear {
            store.updateRecipe(for: frame.id, recipe: recipe)
        }
        .sheet(isPresented: Binding(
            get: { shareItems != nil },
            set: { if !$0 { shareItems = nil } }
        )) {
            if let items = shareItems {
                ShareSheet(items: items)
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
                    Text("Light Table")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            }
            .buttonStyle(.plain)

            Spacer()

            Text("FRAME \(frame.frameCode)")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.75))

            Spacer()

            Menu {
                Button {
                    exportToPhotos()
                } label: {
                    Label("Save to Photos (Full Res)", systemImage: "square.and.arrow.down")
                }
                Button {
                    shareFullResJPEG()
                } label: {
                    Label("Share Developed Print", systemImage: "square.and.arrow.up")
                }
                Button {
                    exportTIFF16()
                } label: {
                    Label("Export 16-bit Archival TIFF", systemImage: "doc.richtext")
                }
                Divider()
                Button(role: .destructive) {
                    recipe = DevelopRecipe.defaults(for: currentStock)
                } label: {
                    Label("Reset Enlarger Recipe", systemImage: "arrow.counterclockwise")
                }
            } label: {
                HStack(spacing: 5) {
                    Text("Export")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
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
                        Text(tab.rawValue.uppercased())
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(active ? .black : .white.opacity(0.68))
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
        case .film:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(FilmStock.Category.allCases, id: \.self) { cat in
                        let stocks = FilmPack.shared.films.filter { $0.stockCategory == cat }
                        if !stocks.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(cat.displayName.uppercased())
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .tracking(1.4)
                                    .foregroundStyle(.white.opacity(0.45))
                                    .padding(.horizontal, 14)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(stocks) { stock in
                                            let selected = recipe.filmId == stock.id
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
                                                    Text("ISO \(stock.iso)")
                                                        .font(.system(size: 9, design: .monospaced))
                                                        .foregroundStyle(.white.opacity(0.55))
                                                }
                                                .frame(width: 96, alignment: .leading)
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
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

        case .paper:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let papers = FilmPack.shared.compatiblePapers(for: currentStock)
                    if currentStock.isSlide {
                        Text("E-6 / K-14 Positive Slide Stock — viewed directly on a D50 lightbox without negative-to-paper printing.")
                            .font(.system(size: 12, design: .monospaced))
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
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(active ? .black : .white.opacity(0.85))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(active ? brass : Color(white: 0.13))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    VStack(spacing: 12) {
                        MechanicalDialView(
                            title: "Print Exposure",
                            value: $recipe.printExposureEV,
                            range: -1.5...1.5,
                            step: 0.05,
                            defaultValue: 0.0,
                            formatValue: { String(format: "%+.2f EV", $0) }
                        )
                        MechanicalDialView(
                            title: "Paper Contrast Grade",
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

        case .light:
            ScrollView {
                VStack(spacing: 12) {
                    MechanicalDialView(
                        title: "Camera Exposure",
                        value: $recipe.exposureEV,
                        range: -3.0...3.0,
                        step: 0.1,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.1f EV", $0) }
                    )
                    MechanicalDialView(
                        title: "White Balance (Kelvin)",
                        value: $recipe.temperatureK,
                        range: 2500...10000,
                        step: 100,
                        defaultValue: 5500,
                        formatValue: { "\(Int($0)) K" }
                    )
                    MechanicalDialView(
                        title: "Green / Magenta Tint",
                        value: $recipe.tint,
                        range: -1.0...1.0,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f", $0) }
                    )
                }
                .padding(.horizontal, 16)
            }

        case .enlarger:
            ScrollView {
                VStack(spacing: 12) {
                    MechanicalDialView(
                        title: "Dichroic Cyan Filter",
                        value: $recipe.enlargerCyan,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f C", $0) },
                        accentColor: Color(red: 0.20, green: 0.78, blue: 0.92)
                    )
                    MechanicalDialView(
                        title: "Dichroic Magenta Filter",
                        value: $recipe.enlargerMagenta,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f M", $0) },
                        accentColor: Color(red: 0.92, green: 0.30, blue: 0.68)
                    )
                    MechanicalDialView(
                        title: "Dichroic Yellow Filter",
                        value: $recipe.enlargerYellow,
                        range: -0.60...0.60,
                        step: 0.02,
                        defaultValue: 0.0,
                        formatValue: { String(format: "%+.2f Y", $0) },
                        accentColor: Color(red: 0.96, green: 0.84, blue: 0.20)
                    )
                }
                .padding(.horizontal, 16)
            }

        case .optics:
            ScrollView {
                VStack(spacing: 12) {
                    MechanicalDialView(
                        title: "Physical Halation Scatter",
                        value: $recipe.halation,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultHalation,
                        formatValue: { String(format: "%.0f%%", $0 * 100) },
                        accentColor: Color(red: 0.95, green: 0.32, blue: 0.20)
                    )
                    MechanicalDialView(
                        title: "Silver Halide Grain",
                        value: $recipe.grain,
                        range: 0.0...1.5,
                        step: 0.02,
                        defaultValue: currentStock.defaultGrain,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                    MechanicalDialView(
                        title: "DIR Chemical Couplers",
                        value: $recipe.dirCoupler,
                        range: 0.0...1.5,
                        step: 0.05,
                        defaultValue: currentStock.isBW ? 0 : 0.7,
                        formatValue: { String(format: "%.0f%%", $0 * 100) }
                    )
                }
                .padding(.horizontal, 16)
            }

        case .frame:
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    ForEach(FilmAspectRatio.allCases) { ratio in
                        let active = recipe.aspectRatio == ratio
                        Button {
                            recipe.aspectRatio = ratio
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Text(ratio.rawValue)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(active ? .black : .white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(active ? brass : Color(white: 0.13))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                Toggle(isOn: $recipe.showDateImprint) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("QUARTZ DATA-BACK IMPRINT")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                        Text("Burns glowing amber-orange date stamp into lower right")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                .tint(Color(red: 1.0, green: 0.50, blue: 0.15))
                .padding(.horizontal, 16)

                Spacer()
            }
            .padding(.top, 8)
        }
    }

    private func loadSourceAndRender() {
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        Task.detached(priority: .userInitiated) {
            guard let cg = FilmEngine.shared.loadSourceCGImage(url: url) else { return }
            let orig = UIImage(cgImage: cg)
            let dev = renderPreviewSync(cg: cg, recipe: currentRecipe, date: frame.capturedAt)
            await MainActor.run {
                self.sourceCGImage = cg
                self.originalPreview = orig
                self.developedPreview = dev
            }
        }
    }

    private func schedulePreviewRender(for newRecipe: DevelopRecipe) {
        renderTask?.cancel()
        guard let cg = sourceCGImage else { return }
        let date = frame.capturedAt
        renderTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 35_000_000)
            if Task.isCancelled { return }
            let dev = renderPreviewSync(cg: cg, recipe: newRecipe, date: date)
            if Task.isCancelled { return }
            await MainActor.run {
                self.developedPreview = dev
            }
        }
    }

    private nonisolated func renderPreviewSync(cg: CGImage, recipe: DevelopRecipe, date: Date) -> UIImage? {
        guard var img = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 1400, applyCrop: true) else {
            return nil
        }
        if recipe.showDateImprint {
            img = ContactSheetRenderer.applyDateImprint(to: img, date: date)
        }
        return img
    }

    private func exportToPhotos() {
        isExporting = true
        store.updateRecipe(for: frame.id, recipe: recipe)
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        let capturedAt = frame.capturedAt
        Task {
            let fullImage: UIImage? = await Task.detached(priority: .userInitiated) {
                guard var img = FilmEngine.shared.developFile(url: url, recipe: currentRecipe, maxDimension: nil, applyCrop: true) else {
                    return nil
                }
                if currentRecipe.showDateImprint {
                    img = ContactSheetRenderer.applyDateImprint(to: img, date: capturedAt)
                }
                return img
            }.value
            if let fullImage {
                do {
                    try await store.saveToPhotoLibrary(fullImage)
                    showToast("Saved Full-Res Print to Photos")
                } catch {
                    showToast("Photo Library Permission Needed")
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
        let capturedAt = frame.capturedAt
        Task {
            let fullImage: UIImage? = await Task.detached(priority: .userInitiated) {
                guard var img = FilmEngine.shared.developFile(url: url, recipe: currentRecipe, maxDimension: nil, applyCrop: true) else {
                    return nil
                }
                if currentRecipe.showDateImprint {
                    img = ContactSheetRenderer.applyDateImprint(to: img, date: capturedAt)
                }
                return img
            }.value
            isExporting = false
            if let fullImage {
                shareItems = [fullImage]
            }
        }
    }

    private func exportTIFF16() {
        isExporting = true
        store.updateRecipe(for: frame.id, recipe: recipe)
        let url = store.originalURL(for: frame)
        let currentRecipe = recipe
        Task {
            let tiffData: Data? = await Task.detached(priority: .userInitiated) {
                guard let cg = FilmEngine.shared.loadSourceCGImage(url: url) else { return nil }
                return FilmEngine.shared.exportTIFF16(image: cg, recipe: currentRecipe)
            }.value
            isExporting = false
            if let tiffData {
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AgXLab_\(frame.frameCode)_\(currentStock.id).tiff")
                try? tiffData.write(to: tmp, options: .atomic)
                shareItems = [tmp]
            } else {
                showToast("16-bit TIFF Export Unavailable")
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
