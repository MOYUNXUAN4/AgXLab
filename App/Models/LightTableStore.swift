import Combine
import Foundation
import ImageIO
import Photos
import SwiftUI
import UIKit

/// Manages persistent storage of captured/imported negatives, non-destructive recipes, favorite presets, and thumbnails on the Light Table.
@MainActor
final class LightTableStore: ObservableObject {
    @Published var frames: [DarkroomFrame] = []
    @Published var presets: [DarkroomPreset] = []
    @Published private(set) var canUndoRecipeSync = false
    @Published private(set) var storageBytes: Int64?
    @Published private var thumbnailRevision = 0
    @Published private var copiedRecipe: DevelopRecipe?
    private var lastRecipeSync: [UUID: DevelopRecipe] = [:]

    private var thumbnailCache: [(id: UUID, image: UIImage, bytes: Int)] = []
    private var thumbnailCacheBytes = 0
    private var memoryWarning: AnyCancellable?
    private var pendingThumbnails: [UUID: DarkroomFrame] = [:]
    private var thumbnailWorker: Task<Void, Never>?
    private var storageRefresh: Task<Void, Never>?
    private var storageNeedsRefresh = false

    private let baseURL: URL
    private let originalsURL: URL
    private let thumbsURL: URL
    private let manifestURL: URL
    private let presetsURL: URL
    private let pendingDeletionsURL: URL

    init(rootURL: URL? = nil) {
        let root = rootURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgXLab", isDirectory: true)
        self.baseURL = root
        self.originalsURL = root.appendingPathComponent("Originals", isDirectory: true)
        self.thumbsURL = root.appendingPathComponent("Thumbs", isDirectory: true)
        self.manifestURL = root.appendingPathComponent("frames.json")
        self.presetsURL = root.appendingPathComponent("presets.json")
        self.pendingDeletionsURL = root.appendingPathComponent("pending-deletions.json")

        let fm = FileManager.default
        try? fm.createDirectory(at: originalsURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: thumbsURL, withIntermediateDirectories: true)
        memoryWarning = NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.thumbnailCache.removeAll(keepingCapacity: false)
                    self?.thumbnailCacheBytes = 0
                }
            }
        if loadManifest() {
            try? finishPendingDeletions(loadPendingDeletions())
        }
        loadPresets()
        refreshStorageUsage()
    }

    func originalURL(for frame: DarkroomFrame) -> URL {
        originalsURL.appendingPathComponent(frame.originalFilename)
    }

    func thumbURL(for frame: DarkroomFrame) -> URL {
        thumbsURL.appendingPathComponent("\(frame.id.uuidString).jpg")
    }

    func thumbnail(for frame: DarkroomFrame) -> UIImage? {
        if let index = thumbnailCache.firstIndex(where: { $0.id == frame.id }) {
            let cached = thumbnailCache.remove(at: index)
            thumbnailCache.append(cached)
            return cached.image
        }
        guard let source = CGImageSourceCreateWithURL(
            thumbURL(for: frame) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary
        ), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ] as CFDictionary) else { return nil }
        let thumbnail = UIImage(cgImage: image)
        let bytes = image.bytesPerRow * image.height
        thumbnailCache.append((frame.id, thumbnail, bytes))
        thumbnailCacheBytes += bytes
        while thumbnailCache.count > 40 || thumbnailCacheBytes > 24 * 1024 * 1024 {
            thumbnailCacheBytes -= thumbnailCache.removeFirst().bytes
        }
        return thumbnail
    }

    private func evictThumbnail(for id: UUID) {
        guard let index = thumbnailCache.firstIndex(where: { $0.id == id }) else { return }
        thumbnailCacheBytes -= thumbnailCache.remove(at: index).bytes
    }

    var nextFrameNumber: Int {
        (frames.map(\.frameNumber).max() ?? 0) + 1
    }

    // Preserve the day on the camera's local calendar, even when importing in a different time zone.
    nonisolated static func imageDate(_ data:Data) -> Date? {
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
        let filename = Self.managedFilename(id: id, isProRAW: isProRAW)
        let fileURL = originalsURL.appendingPathComponent(filename)

        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        return registerFrame(id: id, filename: filename, capturedAt: Self.imageDate(data), isProRAW: isProRAW, recipe: recipe)
    }

    /// The picker calls this once per item so original data and writes stay bounded.
    @discardableResult
    func importFrame(data: Data, isProRAW: Bool, recipe: DevelopRecipe) async -> DarkroomFrame? {
        let id = UUID()
        let filename = Self.managedFilename(id: id, isProRAW: isProRAW)
        let fileURL = originalsURL.appendingPathComponent(filename)
        do {
            let capturedAt = try await Task.detached(priority: .userInitiated) {
                try data.write(to: fileURL, options: .atomic)
                return Self.imageDate(data)
            }.value
            return registerFrame(id: id, filename: filename, capturedAt: capturedAt, isProRAW: isProRAW, recipe: recipe)
        } catch {
            return nil
        }
    }

    private nonisolated static func managedFilename(id: UUID, isProRAW: Bool) -> String {
        "\(id.uuidString).\(isProRAW ? "dng" : "heic")"
    }

    private func registerFrame(
        id: UUID, filename: String, capturedAt: Date?, isProRAW: Bool, recipe: DevelopRecipe
    ) -> DarkroomFrame? {
        let frame = DarkroomFrame(
            id: id,
            capturedAt: capturedAt ?? Date(),
            frameNumber: nextFrameNumber,
            originalFilename: filename,
            isProRAW: isProRAW,
            recipe: recipe
        )
        var updatedFrames = frames
        updatedFrames.insert(frame, at: 0)
        do {
            try persistManifest(updatedFrames)
        } catch {
            try? FileManager.default.removeItem(at: originalURL(for: frame))
            return nil
        }
        frames = updatedFrames
        regenerateThumbnail(for: frame)
        refreshStorageUsage()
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

    /// Commits the manifest before removing app-owned files. The journal allows interrupted cleanup to resume safely.
    func deleteFrames(ids: Set<UUID>) throws {
        let removedFrames = frames.filter { ids.contains($0.id) }
        guard !removedFrames.isEmpty else { return }
        let files = try removedFrames.map { frame in
            let entry = PendingDeletion(id: frame.id, filename: frame.originalFilename)
            guard entry.hasManagedFilename else { throw CocoaError(.fileWriteInvalidFileName) }
            try validateRemoval(at: originalURL(for: frame))
            try validateRemoval(at: thumbURL(for: frame))
            return entry
        }
        let pending = Array(Set(try loadPendingDeletions() + files))
        try JSONEncoder().encode(pending).write(to: pendingDeletionsURL, options: .atomic)

        let remaining = frames.filter { !ids.contains($0.id) }
        try persistManifest(remaining)
        frames = remaining
        for file in files {
            evictThumbnail(for: file.id)
            pendingThumbnails.removeValue(forKey: file.id)
            lastRecipeSync.removeValue(forKey: file.id)
        }
        canUndoRecipeSync = !lastRecipeSync.isEmpty

        defer { refreshStorageUsage() }
        do {
            try finishPendingDeletions(pending)
        } catch {
            throw DeletionError.cleanupPending
        }
    }

    enum DeletionError: Error {
        case cleanupPending
    }

    private struct PendingDeletion: Codable, Hashable {
        let id: UUID
        let filename: String

        var hasManagedFilename: Bool {
            filename == LightTableStore.managedFilename(id: id, isProRAW: true)
                || filename == LightTableStore.managedFilename(id: id, isProRAW: false)
        }
    }

    private func loadPendingDeletions() throws -> [PendingDeletion] {
        guard FileManager.default.fileExists(atPath: pendingDeletionsURL.path) else { return [] }
        return try JSONDecoder().decode([PendingDeletion].self, from: Data(contentsOf: pendingDeletionsURL))
    }

    private func finishPendingDeletions(_ pending: [PendingDeletion]) throws {
        guard !pending.isEmpty else { return }
        let activeIds = Set(frames.map(\.id))
        let activeFiles = Set(frames.map { $0.originalFilename.lowercased() })
        for entry in pending where entry.hasManagedFilename && !activeIds.contains(entry.id) {
            if !activeFiles.contains(entry.filename.lowercased()) {
                try removeManagedFile(at: originalsURL.appendingPathComponent(entry.filename))
            }
            try removeManagedFile(at: thumbsURL.appendingPathComponent("\(entry.id.uuidString).jpg"))
        }
        try FileManager.default.removeItem(at: pendingDeletionsURL)
    }

    private func validateRemoval(at url: URL) throws {
        let expectedParent = baseURL.resolvingSymlinksInPath()
            .appendingPathComponent(url.deletingLastPathComponent().lastPathComponent, isDirectory: true)
        guard url.deletingLastPathComponent().resolvingSymlinksInPath().path == expectedParent.path else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
            return
        }
    }

    private func removeManagedFile(at url: URL) throws {
        try validateRemoval(at: url)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
            return
        }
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

    /// Coalesces recipe changes and runs at most one full thumbnail development at a time.
    func regenerateThumbnail(for frame: DarkroomFrame) {
        pendingThumbnails[frame.id] = frame
        guard thumbnailWorker == nil else { return }
        thumbnailWorker = Task { [weak self] in
            while let self, let id = self.pendingThumbnails.keys.first,
                  let request = self.pendingThumbnails.removeValue(forKey: id) {
                await self.renderThumbnail(for: request)
            }
            self?.thumbnailWorker = nil
        }
    }

    private func renderThumbnail(for frame: DarkroomFrame) async {
        let srcURL = originalURL(for: frame)
        let jpeg = await Task.detached(priority: .utility) {
            autoreleasepool { () -> Data? in
                guard let image = FilmEngine.shared.developFile(
                    url: srcURL, recipe: frame.recipe, maxDimension: 720, applyCrop: true
                ) else { return nil }
                return ContactSheetRenderer.applyFinishing(
                    to: image,
                    recipe: frame.recipe,
                    frameCode: frame.frameCode,
                    capturedAt: frame.capturedAt
                ).jpegData(compressionQuality: 0.85)
            }
        }.value
        guard let jpeg, frames.contains(where: { $0.id == frame.id && $0.recipe == frame.recipe }) else { return }
        do {
            try jpeg.write(to: thumbURL(for: frame), options: .atomic)
        } catch {
            return
        }
        evictThumbnail(for: frame.id)
        thumbnailRevision &+= 1
        refreshStorageUsage()
    }

    private func refreshStorageUsage() {
        storageNeedsRefresh = true
        guard storageRefresh == nil else { return }
        let folders = [originalsURL, thumbsURL]
        storageRefresh = Task { [weak self] in
            while let self, self.storageNeedsRefresh {
                try? await Task.sleep(for: .milliseconds(300))
                self.storageNeedsRefresh = false
                self.storageBytes = await Task.detached(priority: .utility) {
                    let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
                    return folders.reduce(into: Int64(0)) { total, folder in
                        let files = try? FileManager.default.contentsOfDirectory(
                            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
                        )
                        for file in files ?? [] {
                            guard let values = try? file.resourceValues(forKeys: keys),
                                  values.isRegularFile == true else { continue }
                            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                        }
                    }
                }.value
            }
            self?.storageRefresh = nil
        }
    }

    private func loadManifest() -> Bool {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([DarkroomFrame].self, from: data) else {
            return false
        }
        frames = decoded
        return true
    }

    private func saveManifest() {
        try? persistManifest(frames)
    }

    private func persistManifest(_ frames: [DarkroomFrame]) throws {
        try JSONEncoder().encode(frames).write(to: manifestURL, options: .atomic)
    }

    private func loadPresets() {
        let marker = baseURL.appendingPathComponent("starter-recipes-v20")
        let catalog = DarkroomPreset.starterRecipes()
        if let data = try? Data(contentsOf: presetsURL) {
            guard let existing = try? JSONDecoder().decode([DarkroomPreset].self,from:data) else { return }
            presets = existing
            if FileManager.default.fileExists(atPath:marker.path) { return }
            let catalogNames = Set(catalog.map(\.name))
            var insertIndex = presets.firstIndex(where: { catalogNames.contains($0.name) }) ?? presets.endIndex
            for item in catalog {
                if let i = presets.firstIndex(where:{ $0.name == item.name }) {
                    if presets[i].recipe == item.recipe { presets[i].note = item.note }
                } else {
                    presets.insert(item, at: insertIndex)
                    insertIndex += 1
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
