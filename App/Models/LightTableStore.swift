import Foundation
import Photos
import SwiftUI
import UIKit

/// Manages persistent storage of captured/imported negatives, non-destructive recipes, and thumbnails on the Light Table.
@MainActor
final class LightTableStore: ObservableObject {
    @Published var frames: [DarkroomFrame] = []
    @Published var thumbnails: [UUID: UIImage] = [:]

    private let baseURL: URL
    private let originalsURL: URL
    private let thumbsURL: URL
    private let manifestURL: URL

    init(rootURL: URL? = nil) {
        let root = rootURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgXLab", isDirectory: true)
        self.baseURL = root
        self.originalsURL = root.appendingPathComponent("Originals", isDirectory: true)
        self.thumbsURL = root.appendingPathComponent("Thumbs", isDirectory: true)
        self.manifestURL = root.appendingPathComponent("frames.json")

        let fm = FileManager.default
        try? fm.createDirectory(at: originalsURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: thumbsURL, withIntermediateDirectories: true)
        loadManifest()
    }

    func originalURL(for frame: DarkroomFrame) -> URL {
        originalsURL.appendingPathComponent(frame.originalFilename)
    }

    func thumbURL(for frame: DarkroomFrame) -> URL {
        thumbsURL.appendingPathComponent("\(frame.id.uuidString).jpg")
    }

    func thumbnail(for frame: DarkroomFrame) -> UIImage? {
        if let cached = thumbnails[frame.id] { return cached }
        let url = thumbURL(for: frame)
        if let img = UIImage(contentsOfFile: url.path) {
            thumbnails[frame.id] = img
            return img
        }
        return nil
    }

    var nextFrameNumber: Int {
        (frames.map(\.frameNumber).max() ?? 0) + 1
    }

    /// Persists a newly captured or imported photo (HEIF/JPEG/ProRAW DNG) and develops its thumbnail.
    @discardableResult
    func addFrame(data: Data, isProRAW: Bool, recipe: DevelopRecipe) -> DarkroomFrame? {
        let id = UUID()
        let ext = isProRAW ? "dng" : "heic"
        let filename = "\(id.uuidString).\(ext)"
        let fileURL = originalsURL.appendingPathComponent(filename)

        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        let frame = DarkroomFrame(
            id: id,
            capturedAt: Date(),
            frameNumber: nextFrameNumber,
            originalFilename: filename,
            isProRAW: isProRAW,
            recipe: recipe
        )
        frames.insert(frame, at: 0)
        saveManifest()
        regenerateThumbnail(for: frame)
        return frame
    }

    /// Updates a frame's non-destructive recipe and re-renders its Light Table thumbnail.
    func updateRecipe(for frameId: UUID, recipe: DevelopRecipe) {
        guard let idx = frames.firstIndex(where: { $0.id == frameId }) else { return }
        frames[idx].recipe = recipe
        saveManifest()
        regenerateThumbnail(for: frames[idx])
    }

    /// Deletes one or more frames along with their original files and cached thumbnails.
    func deleteFrames(ids: Set<UUID>) {
        let fm = FileManager.default
        for frame in frames where ids.contains(frame.id) {
            try? fm.removeItem(at: originalURL(for: frame))
            try? fm.removeItem(at: thumbURL(for: frame))
            thumbnails.removeValue(forKey: frame.id)
        }
        frames.removeAll { ids.contains($0.id) }
        saveManifest()
    }

    /// Renders a full-resolution developed UIImage (with optional quartz date imprint).
    func renderFullResolution(for frame: DarkroomFrame) -> UIImage? {
        let url = originalURL(for: frame)
        guard let developed = FilmEngine.shared.developFile(url: url, recipe: frame.recipe, maxDimension: nil, applyCrop: true) else {
            return nil
        }
        if frame.recipe.showDateImprint {
            return ContactSheetRenderer.applyDateImprint(to: developed, date: frame.capturedAt)
        }
        return developed
    }

    /// Exports a full-resolution 16-bit uncompressed TIFF Data blob.
    func exportTIFF16(for frame: DarkroomFrame) -> Data? {
        let url = originalURL(for: frame)
        guard let cg = FilmEngine.shared.loadSourceCGImage(url: url) else { return nil }
        return FilmEngine.shared.exportTIFF16(image: cg, recipe: frame.recipe)
    }

    /// Saves a developed image directly to the iOS Photo Library.
    func saveToPhotoLibrary(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "AgXLab.Photos", code: 1, userInfo: [NSLocalizedDescriptionKey: "Photo Library permission denied."])
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    /// Regenerates thumbnail off the main actor.
    func regenerateThumbnail(for frame: DarkroomFrame) {
        let srcURL = originalURL(for: frame)
        let dstURL = thumbURL(for: frame)
        let recipe = frame.recipe
        let capturedAt = frame.capturedAt
        let frameId = frame.id

        Task.detached(priority: .userInitiated) {
            guard var img = FilmEngine.shared.developFile(url: srcURL, recipe: recipe, maxDimension: 720, applyCrop: true) else {
                return
            }
            if recipe.showDateImprint {
                img = ContactSheetRenderer.applyDateImprint(to: img, date: capturedAt)
            }
            if let jpeg = img.jpegData(compressionQuality: 0.85) {
                try? jpeg.write(to: dstURL, options: .atomic)
            }
            let finalImg = img
            await MainActor.run {
                self.thumbnails[frameId] = finalImg
            }
        }
    }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([DarkroomFrame].self, from: data) else {
            return
        }
        frames = decoded
        for frame in decoded {
            let url = thumbURL(for: frame)
            if let img = UIImage(contentsOfFile: url.path) {
                thumbnails[frame.id] = img
            }
        }
    }

    private func saveManifest() {
        guard let data = try? JSONEncoder().encode(frames) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }
}
