import SwiftUI
import PhotosUI
import ImageIO

struct StockPhoto: Decodable {
    let file: String
    let author: String
    let source: String
    let license: String
    let licenseURL: String
    let title: String
    let crop: [CGFloat]?

    static let all: [String: StockPhoto] = {
        guard let url = Bundle.main.url(forResource: "StockPhotos", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let photos = try? JSONDecoder().decode([String: StockPhoto].self, from: data) else { return [:] }
        return photos
    }()

    var url: URL? { Bundle.main.url(forResource: file, withExtension: nil) }
}

final class StockPhotoLibrary: ObservableObject {
    static let shared = StockPhotoLibrary()
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("StockPhotos", isDirectory: true)
    @Published private(set) var custom = Set<String>()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 32
        cache.totalCostLimit = 10 * 1024 * 1024
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        custom = Set(files.filter { $0.pathExtension == "jpg" }.map { $0.deletingPathExtension().lastPathComponent })
    }

    private func local(_ id: String) -> URL { directory.appendingPathComponent(id + ".jpg") }
    func hasPhoto(_ id: String) -> Bool { custom.contains(id) || StockPhoto.all[id] != nil }

    static func thumbnail(_ source: CGImageSource, size: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size
        ] as CFDictionary)
    }

    func image(_ id: String, large: Bool = false) -> UIImage? {
        let key = id as NSString
        if !large, let cached = cache.object(forKey: key) { return cached }
        let bundled = StockPhoto.all[id]
        let personal = custom.contains(id)
        guard let url = personal ? local(id) : bundled?.url,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              var cg = Self.thumbnail(source, size: large ? 960 : 350) else { return nil }
        if !personal, let c = bundled?.crop, c.count == 4 {
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            let rect = CGRect(x: c[0]*w, y: c[1]*h, width: c[2]*w, height: c[3]*h)
            if let cropped = cg.cropping(to: rect.integral) { cg = cropped }
        }
        let photo = UIImage(cgImage: cg)
        if !large { cache.setObject(photo, forKey: key, cost: cg.bytesPerRow * cg.height) }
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
        cache.removeObject(forKey: id as NSString)
        custom.insert(id)
    }

    func restore(_ id: String) throws {
        try FileManager.default.removeItem(at: local(id))
        cache.removeObject(forKey: id as NSString)
        custom.remove(id)
    }
}

struct FilmCartridge: View {
    let stock: FilmStock
    var width: CGFloat
    @ObservedObject private var library = StockPhotoLibrary.shared

    var body: some View {
        Group {
            if let photo = library.image(stock.id) {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                IllustratedCartridge(stock: stock, width: width * 0.67)
                    .frame(width: width, height: width)
                    .overlay(alignment: .bottomTrailing) {
                        Text("示意")
                            .font(.system(size: 8, weight: .medium))
                            .padding(.horizontal, 3).padding(.vertical, 2)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 3))
                    }
            }
        }
        .frame(width: width, height: width)
        .background(Color(white: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 6))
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
                        Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 380)
                    } else {
                        IllustratedCartridge(stock: stock, width: 145)
                        Text("胶卷示意图 · 可以用自己的实拍替换").font(.caption).foregroundStyle(.secondary)
                    }
                    if library.custom.contains(stock.id) {
                        Text("我的实拍 · 仅保存在本机")
                        Button("移除自选封面", role: .destructive) {
                            do { try library.restore(stock.id) } catch { self.error = true }
                        }
                    } else if let entry = StockPhoto.all[stock.id] {
                        Text(entry.title).font(.caption)
                        Text("摄影  \(entry.author)").font(.subheadline)
                        if let url = URL(string: entry.source), let license = URL(string: entry.licenseURL) {
                            HStack { Link("来源", destination: url); Link(entry.license, destination: license) }
                        }
                        Text("缩略图可能只展示原照局部，沿用原图许可。").font(.caption2).foregroundStyle(.secondary)
                    }
                    PhotosPicker(selection: $item, matching: .images) {
                        Label("从相册选实物照", systemImage: "photo.on.rectangle")
                    }.buttonStyle(.borderedProminent).disabled(busy)
                    Text("只更改这款胶卷在本机的封面，不影响冲洗效果。").font(.caption).foregroundStyle(.secondary)
                }.padding()
            }
            .navigationTitle(stock.name).navigationBarTitleDisplayMode(.inline)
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
        }.preferredColorScheme(.dark)
    }
}
