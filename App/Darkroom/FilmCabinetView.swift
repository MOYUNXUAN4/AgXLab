import SwiftUI
import UIKit

private let cabinetGold = Color(hex: "#EBC484")
private let cabinetWall = Color(hex: "#141314")
private let cabinetInk = Color(hex: "#F5EBDC")
private let cabinetMuted = Color(hex: "#BDB2A5")

struct FilmQuickShelf: View {
    let stock: FilmStock
    @Binding var neutral: Bool
    let openCabinet: () -> Void
    let select: (FilmStock) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(neutral ? "中性底色" : stock.name)
                        .font(.system(size: 16, weight: .semibold, design: .serif))
                        .foregroundStyle(cabinetInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button(action: openCabinet) {
                        Label("胶片柜 \(FilmPack.shared.films.count)", systemImage: "chevron.up")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(cabinetGold)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(.white.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("打开完整胶片柜")
                }
                HStack(alignment: .top, spacing: 8) {
                    Text(neutral ? "保留原始色彩。选一卷胶片即可重新启用冲印效果。" : stock.guideText)
                        .font(.system(size: 11))
                        .foregroundStyle(cabinetMuted)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    neutralButton
                }
                .frame(height: 30, alignment: .top)
            }
            .padding(.horizontal, 14)

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(FilmPack.shared.films) { item in
                            let selected = !neutral && item.id == stock.id
                            Button { select(item) } label: {
                                VStack(spacing: 3) {
                                    FilmCartridge(stock: item, width: 65)
                                    Text(item.shortCode)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.68)
                                }
                                .foregroundStyle(selected ? cabinetGold : cabinetInk)
                                .frame(width: 83, height: 93)
                                .background(selected ? cabinetGold.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(selected ? cabinetGold.opacity(0.58) : .clear)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                            .accessibilityHint(item.guideText)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(stock.id, anchor: .center) }
                .onChange(of: stock.id) { _, id in
                    withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            .background { FilmShelfBacking(ledge: 0.67) }
        }
        .frame(maxHeight: .infinity, alignment: .center)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 18).onEnded { drag in
            let vertical = -drag.translation.height
            if vertical > 28 && vertical > abs(drag.translation.width) * 1.4 {
                openCabinet()
            }
        })
    }

    private var neutralButton: some View {
        Button { neutral.toggle() } label: {
            Label("中性", systemImage: "circle.lefthalf.filled")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(neutral ? cabinetWall : cabinetMuted)
                .padding(.horizontal, 7)
                .frame(minHeight: 26)
                .background(neutral ? cabinetGold : .white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("中性底色")
        .accessibilityAddTraits(neutral ? .isSelected : [])
        .accessibilityHint("切换是否跳过胶卷和相纸冲印")
    }
}

struct FilmCabinetView: View {
    let recipe: DevelopRecipe
    @Binding var source: DecodedSourceTexture?
    let previews: FilmCabinetPreviews
    let apply: (FilmStock) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var category: FilmStock.Category?
    @State private var selected: FilmStock?
    @State private var photoDetail: FilmStock?
    @State private var photosOnly = false
    @ObservedObject private var photos = StockPhotoLibrary.shared

    init(recipe: DevelopRecipe, source: Binding<DecodedSourceTexture?>, previews: FilmCabinetPreviews, apply: @escaping (FilmStock) -> Void) {
        self.recipe = recipe
        _source = source
        self.previews = previews
        self.apply = apply
        _selected = State(initialValue: recipe.post.neutralBase ? nil : FilmPack.shared.film(id: recipe.filmId))
    }

    private var results: [FilmStock] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        let stocks = FilmPack.shared.films
        let photographed = stocks.filter { photos.hasPhoto($0.id) }
        let ordered = photosOnly ? photographed : photographed + stocks.filter { !photos.hasPhoto($0.id) }
        return ordered.filter { stock in
            guard category == nil || stock.stockCategory == category else { return false }
            let searchText = "\(stock.name) \(stock.shortCode) ISO \(stock.iso) \(stock.processTag) \(stock.stockCategory.displayName) \(stock.guideText) \(stock.id)"
            return terms.allSatisfy { searchText.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            filters
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) {
                        ForEach(results) { stock in
                            Button {
                                selected = stock
                                searching = false
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                FilmCabinetCard(
                                    stock: stock,
                                    selected: selected?.id == stock.id,
                                    recipe: recipe,
                                    source: source,
                                    previews: previews
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(stock.name)，ISO \(stock.iso)，\(stock.processTag)")
                            .accessibilityHint(stock.guideText)
                            .accessibilityAddTraits(selected?.id == stock.id ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.top)
            }
            footer
        }
        .background(cabinetWall.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $photoDetail) { stock in StockPhotoDetail(stock: stock) }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("胶片柜")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(cabinetInk)
                    .accessibilityAddTraits(.isHeader)
                Text("\(results.count) 款胶卷")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(cabinetMuted)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(cabinetInk)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭胶片柜")
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(cabinetGold)
            TextField("搜索胶卷、场景、色调或 ISO", text: $query)
                .foregroundStyle(cabinetInk)
                .focused($searching)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { searching = false }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(cabinetMuted)
                        .frame(width: 28, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 42)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.12)) }
        .padding(.horizontal, 14)
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                Button {
                    photosOnly.toggle()
                } label: {
                    Label("只看实拍", systemImage: photosOnly ? "checkmark.circle.fill" : "camera")
                        .font(.caption.bold())
                        .foregroundStyle(photosOnly ? cabinetWall : cabinetGold)
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(photosOnly ? cabinetGold : Color.white.opacity(0.07), in: Capsule())
                }
                filter("全部", category: nil)
                ForEach(FilmStock.Category.allCases, id: \.self) { item in
                    filter(item.displayName, category: item)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    private func filter(_ title: String, category item: FilmStock.Category?) -> some View {
        let active = category == item
        return Button {
            category = item
            searching = false
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? cabinetWall : cabinetMuted)
                .padding(.horizontal, 11)
                .frame(minHeight: 34)
                .background(active ? cabinetGold : .white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(selected?.name ?? "选择胶卷")
                    .font(.system(.subheadline, design: .serif, weight: .semibold))
                    .foregroundStyle(cabinetInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let selected {
                    Text(selected.guideText)
                        .font(.caption2)
                        .foregroundStyle(cabinetMuted)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let selected {
                Button { photoDetail = selected } label: {
                    VStack(spacing: 2) {
                        Image(systemName: photos.hasPhoto(selected.id) ? "photo" : "camera.badge.plus")
                        Text(photos.hasPhoto(selected.id) ? "看实物" : "补实拍").font(.caption2)
                    }.frame(minWidth: 44, minHeight: 44).foregroundStyle(cabinetGold)
                }
            }
            Button {
                guard let selected else { return }
                apply(selected)
                dismiss()
            } label: {
                Text("应用胶卷")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(cabinetWall)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 44)
                    .background(cabinetGold, in: Capsule())
                    .opacity(selected == nil ? 0.42 : 1)
            }
            .buttonStyle(.plain)
            .disabled(selected == nil)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .background {
            cabinetWall.overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            }
        }
    }
}

private struct FilmCabinetCard: View {
    let stock: FilmStock
    let selected: Bool
    let recipe: DevelopRecipe
    let source: DecodedSourceTexture?
    let previews: FilmCabinetPreviews

    @State private var sample: UIImage?
    @ObservedObject private var library = StockPhotoLibrary.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 3) {
                    if library.hasPhoto(stock.id) {
                        FilmCartridge(stock: stock, width: 85)
                    }
                    contactPrint
                        .overlay(alignment: .bottomTrailing) {
                            Text("试片").font(.system(size: 9, weight: .medium))
                                .padding(3).background(.black.opacity(0.66)).foregroundStyle(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .frame(height: 85)
                .padding(7)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(cabinetWall, cabinetGold)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(height: 99)
            .clipped()

            Text(stock.name)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .foregroundStyle(selected ? cabinetGold : cabinetInk)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.78)
                .padding(.horizontal, 9)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    tag("ISO \(stock.iso)")
                    tag(library.hasPhoto(stock.id) ? stock.processTag : "暂无实拍")
                }
                Text("ISO \(stock.iso) · \(stock.processTag)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(cabinetMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#222022"))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(selected ? cabinetGold : .white.opacity(0.10), lineWidth: selected ? 1.2 : 1)
        }
        .task(id: source.map { ObjectIdentifier($0.texture) }, priority: .utility) {
            guard let source else { return }
            let image = await previews.preview(for: stock, source: source, recipe: recipe)
            if !Task.isCancelled { sample = image }
        }
    }

    private var contactPrint: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let sample {
                    Image(uiImage: sample)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 14, weight: .ultraLight))
                        .foregroundStyle(cabinetMuted.opacity(0.65))
                }
            }
            .clipped()
        }

        .shadow(color: .black.opacity(0.75), radius: 3, x: 1, y: 3)
        .accessibilityHidden(true)
    }

    private func tag(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(cabinetMuted)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 3))
            .fixedSize()
    }
}

private struct FilmShelfBacking: View {
    let ledge: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: "#181617"), Color(hex: "#2D2622"), Color(hex: "#161416")], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(.black.opacity(0.28)).frame(height: 1)
                Rectangle().fill(.black.opacity(0.62)).frame(height: 6)
                    .offset(y: proxy.size.height * ledge)
                Rectangle().fill(cabinetGold.opacity(0.12)).frame(height: 1)
                    .offset(y: proxy.size.height * ledge)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A serial renderer to keep a fast scroll from submitting concurrent Metal workloads.
actor FilmCabinetPreviews {
    private final class Entry {
        let source: ObjectIdentifier
        let recipe: DevelopRecipe
        let image: UIImage

        init(source: ObjectIdentifier, recipe: DevelopRecipe, image: UIImage) {
            self.source = source
            self.recipe = recipe
            self.image = image
        }
    }

    private let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 36
        cache.totalCostLimit = 7 * 1024 * 1024
        return cache
    }()

    func preview(for stock: FilmStock, source: DecodedSourceTexture, recipe: DevelopRecipe) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        var sampleRecipe = recipe
        if sampleRecipe.filmId != stock.id || sampleRecipe.post.neutralBase {
            sampleRecipe.selectFilm(stock)
        }
        let sourceID = ObjectIdentifier(source.texture)
        let key = stock.id as NSString
        if let entry = cache.object(forKey: key), entry.source == sourceID, entry.recipe == sampleRecipe {
            return entry.image
        }
        guard let image = FilmEngine.shared.developTexture(source, recipe: sampleRecipe, maxDimension: 224) else {
            return nil
        }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(Entry(source: sourceID, recipe: sampleRecipe, image: image), forKey: key, cost: cost)
        return image
    }
}
