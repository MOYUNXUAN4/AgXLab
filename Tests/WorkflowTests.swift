import XCTest
import UIKit
@testable import AgXLab

final class WorkflowTests: XCTestCase {
    func testAllBundled3DFilmCartridges() throws {
        let films = FilmPack.shared.films
        XCTAssertEqual(films.count, 73)
        for stock in films {
            let url = try XCTUnwrap(StockPhotoLibrary.bundledCartridgeURL(for: stock.id), "Missing 3D cartridge PNG for \(stock.id)")
            let image = try XCTUnwrap(UIImage(contentsOfFile: url.path), "Unreadable 3D cartridge PNG for \(stock.id)")
            XCTAssertGreaterThan(image.size.width, 100, stock.id)
            XCTAssertGreaterThan(image.size.height, 150, stock.id)
            XCTAssertNotNil(StockPhotoLibrary.shared.image(stock.id), stock.id)
        }
    }

    @MainActor
    func testDeleteSelectedPreservesRemainingFilesAndManifest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LightTableStore(rootURL: root)
        let ids = (0..<3).map { _ in UUID() }
        let frames = ids.enumerated().map { i, id in
            DarkroomFrame(id: id, capturedAt: Date(), frameNumber: i, originalFilename: id.uuidString + ".heic",
                          isProRAW: false, recipe: DevelopRecipe())
        }
        store.frames = frames
        for frame in frames {
            try Data([1]).write(to: store.originalURL(for: frame))
            try Data([2]).write(to: store.thumbURL(for: frame))
        }
        try store.deleteFrames(ids: [ids[0], ids[2]])
        for frame in frames {
            XCTAssertEqual(FileManager.default.fileExists(atPath: store.originalURL(for: frame).path), frame.id == ids[1])
            XCTAssertEqual(FileManager.default.fileExists(atPath: store.thumbURL(for: frame).path), frame.id == ids[1])
        }
        XCTAssertEqual(LightTableStore(rootURL: root).frames.map(\.id), [ids[1]])
        try store.deleteFrames(ids: [ids[1]])
        XCTAssertTrue(LightTableStore(rootURL: root).frames.isEmpty)
    }

    func testTileBoundariesWithGrainHalationAndGeometry() throws {
        let engine = FilmEngine.shared
        guard engine.device != nil else { throw XCTSkip("Metal unavailable") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 387, height: 259), format: fmt).image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 387, height: 259))
            for i in stride(from: 0, to: 387, by: 31) {
                UIColor.white.setFill()
                ctx.fill(CGRect(x: i, y: i % 57, width: 7, height: 195))
            }
        }
        try XCTUnwrap(image.pngData()).write(to: url)
        let source = try XCTUnwrap(engine.loadSourceTexture(url: url, maxDimension: nil))
        var recipe = DevelopRecipe()
        recipe.renderMode = .modernFilm
        recipe.halation = 1
        recipe.grain = 0.6
        recipe.latitude = 1.0
        recipe.highlightChroma = 0.82
        recipe.post.straighten = 7
        recipe.post.spots = [CloneSpot()]
        recipe.post.nightDenoise = 0.4
        recipe.styleStrength = 73
        func bytes(_ size: Int) throws -> [UInt8] {
            let result = try XCTUnwrap(engine.developTexture(source, recipe: recipe, applyCrop: false, tileSize: size)?.cgImage)
            let data = try XCTUnwrap(result.dataProvider?.data)
            return Array(data as Data)
        }
        let single = try bytes(512)
        let tiles = try bytes(127)
        XCTAssertEqual(single.count, tiles.count)
        XCTAssertGreaterThan(Set(single).count, 8)
        var worst = 0
        for (a,b) in zip(single, tiles) { worst = max(worst, abs(Int(a) - Int(b))) }
        XCTAssertLessThanOrEqual(worst, 2)
    }
}
