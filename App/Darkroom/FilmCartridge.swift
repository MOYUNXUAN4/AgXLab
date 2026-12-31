import ImageIO
import PhotosUI
import SwiftUI

/// Loads bundled studio-rendered 3D 135/120 film roll PNGs (and optional user-chosen custom covers).
final class StockPhotoLibrary: ObservableObject {
    static let shared = StockPhotoLibrary()
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("StockPhotos", isDirectory: true)
    @Published private(set) var custom = Set<String>()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
        cache.totalCostLimit = 12 * 1024 * 1024
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        custom = Set(files.filter { $0.pathExtension == "jpg" }.map { $0.deletingPathExtension().lastPathComponent })
    }

    private func local(_ id: String) -> URL { directory.appendingPathComponent(id + ".jpg") }

    static func bundledCartridgeURL(for id: String) -> URL? {
        Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "Cartridges")
            ?? Bundle.main.url(forResource: id, withExtension: "png")
    }

    func hasCustomCover(_ id: String) -> Bool { custom.contains(id) }
    func hasPhoto(_ id: String) -> Bool { custom.contains(id) || Self.bundledCartridgeURL(for: id) != nil }

    static func thumbnail(_ source: CGImageSource, size: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size
        ] as CFDictionary)
    }

    func image(_ id: String, large: Bool = false) -> UIImage? {
        let key = (large ? "L:" : "S:") + id as NSString
        if let cached = cache.object(forKey: key) { return cached }

        if custom.contains(id) {
            let url = local(id)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = Self.thumbnail(source, size: large ? 960 : 350) else { return nil }
            let photo = UIImage(cgImage: cg)
            cache.setObject(photo, forKey: key, cost: cg.bytesPerRow * cg.height)
            return photo
        }

        guard let url = Self.bundledCartridgeURL(for: id),
              let photo = UIImage(contentsOfFile: url.path) else { return nil }
        let cost = photo.cgImage.map { $0.bytesPerRow * $0.height } ?? (220 * 368 * 4)
        cache.setObject(photo, forKey: key, cost: cost)
        return photo
    }

    @MainActor func save(_ item: PhotosPickerItem, id: String) async throws {
        guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
        let jpeg = try await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let img = StockPhotoLibrary.thumbnail(src, size: 960),
                  let encoded = UIImage(cgImage: img).jpegData(compressionQuality: 0.9)
            else { throw CocoaError(.fileReadCorruptFile) }
            return encoded
        }.value
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try jpeg.write(to: local(id), options: .atomic)
        cache.removeObject(forKey: ("S:" + id) as NSString)
        cache.removeObject(forKey: ("L:" + id) as NSString)
        custom.insert(id)
    }

    func restore(_ id: String) throws {
        try FileManager.default.removeItem(at: local(id))
        cache.removeObject(forKey: ("S:" + id) as NSString)
        cache.removeObject(forKey: ("L:" + id) as NSString)
        custom.remove(id)
    }
}

/// Studio-lit 3D 135 metal canister / 120 paper roll display, floating cleanly on the darkroom shelf.
struct FilmCartridge: View {
    let stock: FilmStock
    var width: CGFloat
    var height: CGFloat? = nil
    @ObservedObject private var library = StockPhotoLibrary.shared

    private var resolvedHeight: CGFloat {
        height ?? round(width * 1.48)
    }

    var body: some View {
        Group {
            if library.hasCustomCover(stock.id), let photo = library.image(stock.id) {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: width)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else if let roll = library.image(stock.id) {
                Image(uiImage: roll)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: width, height: resolvedHeight, alignment: .bottom)
            } else {
                IllustratedCartridge(stock: stock, width: width * 0.72)
                    .frame(width: width, height: resolvedHeight, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

struct StockPhotoDetail: View {
    let stock: FilmStock
    @ObservedObject private var library = StockPhotoLibrary.shared
    @State private var item: PhotosPickerItem?
    @State private var error = false
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let photo = library.image(stock.id, large: true) {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: library.hasCustomCover(stock.id) ? 10 : 0))
                    } else {
                        IllustratedCartridge(stock: stock, width: 145)
                    }

                    Text(stock.guideText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    if library.hasCustomCover(stock.id) {
                        Text("已使用自选相册封面 · 仅保存在本机")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("恢复默认 3D 胶卷罐", role: .destructive) {
                            do { try library.restore(stock.id) } catch { self.error = true }
                        }
                    }

                    PhotosPicker(selection: $item, matching: .images) {
                        Label("从相册自定义封面", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)

                    Text("只更改这款胶卷在本机的封面，不影响 41 波段物理冲洗效果。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle(stock.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .onChange(of: item) { _, selection in
                guard let selection else { return }
                busy = true
                Task {
                    defer { item = nil; busy = false }
                    do { try await library.save(selection, id: stock.id) }
                    catch { self.error = true }
                }
            }
            .alert("无法更新封面", isPresented: $error) { Button("好") {} }
        }
        .preferredColorScheme(.dark)
    }
}
