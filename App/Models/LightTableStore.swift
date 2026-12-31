import Foundation
import ImageIO
import Photos
import SwiftUI
import UIKit

/// Manages persistent storage of captured/imported negatives, non-destructive recipes, favorite presets, and thumbnails on the Light Table.
@MainActor
final class LightTableStore: ObservableObject {
    @Published var frames: [DarkroomFrame] = []
    @Published var thumbnails: [UUID: UIImage] = [:]
    @Published var presets: [DarkroomPreset] = []
    @Published private(set) var canUndoRecipeSync = false
    @Published private var copiedRecipe: DevelopRecipe?
    private var lastRecipeSync: [UUID: DevelopRecipe] = [:]

    private let baseURL: URL
    private let originalsURL: URL
    private let thumbsURL: URL
    private let manifestURL: URL
    private let presetsURL: URL

    init(rootURL: URL? = nil) {
        let root = rootURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgXLab", isDirectory: true)
        self.baseURL = root
        self.originalsURL = root.appendingPathComponent("Originals", isDirectory: true)
        self.thumbsURL = root.appendingPathComponent("Thumbs", isDirectory: true)
        self.manifestURL = root.appendingPathComponent("frames.json")
        self.presetsURL = root.appendingPathComponent("presets.json")

        let fm = FileManager.default
        try? fm.createDirectory(at: originalsURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: thumbsURL, withIntermediateDirectories: true)
        loadManifest()
        loadPresets()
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

    // Preserve the day on the camera's local calendar, even when importing in a different time zone.
    static func imageDate(_ data:Data) -> Date? {
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [String:Any],
              let exif = properties[kCGImagePropertyExifDictionary as String] as? [String:Any],
              let date = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from:date)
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
            capturedAt: Self.imageDate(data) ?? Date(),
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
        guard frames[idx].recipe != recipe else { return }
        lastRecipeSync.removeValue(forKey: frameId)
        canUndoRecipeSync = !lastRecipeSync.isEmpty
        frames[idx].recipe = recipe
        saveManifest()
        regenerateThumbnail(for: frames[idx])
    }

    func copyDevelopSettings(from frameId: UUID) {
        copiedRecipe = frames.first(where: { $0.id == frameId })?.recipe
    }

    var hasCopiedDevelopSettings: Bool { copiedRecipe != nil }

    func pasteDevelopSettings(to frameIds: Set<UUID>) {
        guard let copiedRecipe else { return }
        lastRecipeSync = [:]
        for idx in frames.indices where frameIds.contains(frames[idx].id) {
            lastRecipeSync[frames[idx].id] = frames[idx].recipe
            frames[idx].recipe = copiedRecipe
            regenerateThumbnail(for: frames[idx])
        }
        guard !lastRecipeSync.isEmpty else { return }
        canUndoRecipeSync = true
        saveManifest()
    }

    func undoLastRecipeSync() {
        guard canUndoRecipeSync else { return }
        for idx in frames.indices {
            if let recipe = lastRecipeSync[frames[idx].id] {
                frames[idx].recipe = recipe
                regenerateThumbnail(for: frames[idx])
            }
        }
        lastRecipeSync.removeAll()
        canUndoRecipeSync = false
        saveManifest()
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

    // MARK: - Favorite Darkroom Recipe Presets

    @discardableResult
    func savePreset(name: String, recipe: DevelopRecipe) -> DarkroomPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? FilmPack.shared.film(id: recipe.filmId).shortCode : trimmed
        let preset = DarkroomPreset(id: UUID(), name: title, createdAt: Date(), recipe: recipe)
        presets.insert(preset, at: 0)
        persistPresets()
        return preset
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        persistPresets()
    }

    /// Saves a developed image directly to the iOS Photo Library.
    func saveToPhotoLibrary(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "AgXLab.Photos", code: 1, userInfo: [NSLocalizedDescriptionKey: "未授予系统相册写入权限"])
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
        let frameCode = frame.frameCode
        let frameId = frame.id

        Task.detached(priority: .userInitiated) {
            guard let developed = FilmEngine.shared.developFile(url: srcURL, recipe: recipe, maxDimension: 720, applyCrop: true) else {
                return
            }
            let finalImg = ContactSheetRenderer.applyFinishing(
                to: developed,
                recipe: recipe,
                frameCode: frameCode,
                capturedAt: capturedAt
            )
            let jpeg = finalImg.jpegData(compressionQuality: 0.85)
            await MainActor.run {
                guard self.frames.contains(where: { $0.id == frameId && $0.recipe == recipe }) else { return }
                if let jpeg { try? jpeg.write(to: dstURL, options: .atomic) }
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

    private func loadPresets() {
        let marker = baseURL.appendingPathComponent("starter-recipes-v15")
        let catalog = DarkroomPreset.starterRecipes()
        if let data = try? Data(contentsOf: presetsURL) {
            guard let existing = try? JSONDecoder().decode([DarkroomPreset].self,from:data) else { return }
            presets = existing
            if FileManager.default.fileExists(atPath:marker.path) { return }
            for item in catalog {
                if let i = presets.firstIndex(where:{ $0.name == item.name }) {
                    if presets[i].recipe == item.recipe { presets[i].note = item.note }
                } else {
                    presets.append(item)
                }
            }
        } else {
            presets = catalog
        }
        if let data = try? JSONEncoder().encode(presets) {
            do {
                try data.write(to:presetsURL,options:.atomic)
                try Data().write(to:marker,options:.atomic)
            } catch { return }
        }
    }

    private func persistPresets() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        try? data.write(to: presetsURL, options: .atomic)
    }
}
