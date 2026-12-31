import XCTest
@testable import AgXLab

final class AgXLabTests: XCTestCase {

    func testFilmPackLoadsAll82UpstreamProfiles() {
        let pack = FilmPack.shared
        XCTAssertEqual(pack.wavelengths.count, 41)
        XCTAssertEqual(pack.enlargerSPD.count, 41)
        XCTAssertEqual(pack.dichroicCMY.count, 41 * 3)
        XCTAssertEqual(pack.viewXYZMatrix.count, 3 * 41)
        XCTAssertEqual(pack.xyzToSRGB.count, 9)

        XCTAssertEqual(pack.films.count, 73, "Expected all 73 deduplicated upstream open-source film stocks")
        XCTAssertEqual(pack.papers.count, 9, "Expected all 9 open-source print papers")

        for film in pack.films {
            XCTAssertEqual(film.exposureMatrix.count, 9, "Bad exposureMatrix for \(film.id)")
            XCTAssertEqual(film.channelDensity.count, 41 * 3, "Bad channelDensity for \(film.id)")
            XCTAssertEqual(film.baseDensity.count, 41, "Bad baseDensity for \(film.id)")
            XCTAssertEqual(film.densityCurves.count, 128 * 3, "Bad densityCurves for \(film.id)")
            if !film.isSlide {
                XCTAssertFalse(film.paperCalibrations.isEmpty, "Missing enlarger calibrations for \(film.id)")
            }
        }

        for paper in pack.papers {
            XCTAssertEqual(paper.sensitivity.count, 41 * 3, "Bad sensitivity for \(paper.id)")
            XCTAssertEqual(paper.channelDensity.count, 41 * 3, "Bad channelDensity for \(paper.id)")
            XCTAssertEqual(paper.baseDensity.count, 41, "Bad baseDensity for \(paper.id)")
            XCTAssertEqual(paper.densityCurves.count, 128 * 3, "Bad densityCurves for \(paper.id)")
        }

        // Verify iconic newly synced upstream profiles exist
        let ids = Set(pack.films.map(\.id))
        XCTAssertTrue(ids.contains("fujifilm_reala_ace_negs"))
        XCTAssertTrue(ids.contains("fujifilm_eterna_250d_negs"))
        XCTAssertTrue(ids.contains("cinestill_400d_fotufilm"))
        XCTAssertTrue(ids.contains("harman_phoenix_200_fotufilm"))
        XCTAssertTrue(ids.contains("fujifilm_velvia_50_fotufilm"))
        XCTAssertTrue(ids.contains("ilford_delta_3200_fotufilm"))
    }

    func testFilmUniformsAlignmentMatchesMetal() {
        // Metal float4 alignment guarantees 16-byte stride boundaries (13 x 16 = 208 bytes)
        XCTAssertEqual(MemoryLayout<FilmUniforms>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<FilmUniforms>.stride, 208)
    }

    func testDevelopRecipeCodableAndStockSwitch() throws {
        let portra = FilmPack.shared.film(id: "kodak_portra_400")
        let cinestill = FilmPack.shared.film(id: "cinestill_800t")
        let hp5 = FilmPack.shared.film(id: "ilford_hp5_plus_400")

        var recipe = DevelopRecipe.defaults(for: portra)
        recipe.exposureEV = 0.7
        recipe.temperatureK = 4800
        recipe.enlargerMagenta = 0.12

        let encoded = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(DevelopRecipe.self, from: encoded)
        XCTAssertEqual(decoded, recipe)

        recipe.selectFilm(cinestill)
        XCTAssertEqual(recipe.filmId, "cinestill_800t")
        XCTAssertGreaterThan(recipe.halation, 0.5)
        XCTAssertEqual(recipe.enlargerMagenta, 0)
        XCTAssertEqual(recipe.exposureEV, 0.7)

        recipe.selectFilm(hp5)
        XCTAssertEqual(recipe.paperId, "ilford_multigrade_iv_rc")
        XCTAssertEqual(recipe.dirCoupler, 0)
    }

    func testWhiteBalanceAndAspectCropGeometry() {
        let neutral = FilmEngine.whiteBalanceGains(kelvin: 5500, tint: 0)
        XCTAssertEqual(neutral.x, 1.0, accuracy: 0.01)
        XCTAssertEqual(neutral.y, 1.0, accuracy: 0.01)
        XCTAssertEqual(neutral.z, 1.0, accuracy: 0.01)

        let warm = FilmEngine.whiteBalanceGains(kelvin: 7500, tint: 0)
        XCTAssertGreaterThan(warm.x, warm.z)

        let cool = FilmEngine.whiteBalanceGains(kelvin: 3200, tint: 0)
        XCTAssertGreaterThan(cool.z, cool.x)

        let sq = FilmEngine.cropRect(sourceWidth: 1200, sourceHeight: 1600, aspect: .square6x6)
        XCTAssertEqual(sq.x, 0, accuracy: 0.001)
        XCTAssertEqual(sq.z, 1.0, accuracy: 0.001)
        XCTAssertEqual(sq.w, 0.75, accuracy: 0.005)
        XCTAssertEqual(sq.y, 0.125, accuracy: 0.005)

        let xpan = FilmEngine.cropRect(sourceWidth: 1200, sourceHeight: 1600, aspect: .xpan)
        XCTAssertEqual(xpan.z, 1.0, accuracy: 0.001)
        XCTAssertLessThan(xpan.w, 0.35)
    }

    func testContactSheetAndDateImprintRendering() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400), format: format).image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }

        let dated = ContactSheetRenderer.applyDateImprint(to: sample, date: Date())
        XCTAssertEqual(Int(dated.size.width), 600)
        XCTAssertEqual(Int(dated.size.height), 400)

        let frame = DarkroomFrame(
            id: UUID(),
            capturedAt: Date(),
            frameNumber: 1,
            originalFilename: "test.jpg",
            isProRAW: false,
            recipe: DevelopRecipe.defaults(for: FilmPack.shared.film(id: "kodak_portra_400"))
        )
        let sheet = ContactSheetRenderer.renderContactSheet(items: [(frame, dated)], rollTitle: "TEST ROLL")
        XCTAssertEqual(Int(sheet.size.width), 2400)
        XCTAssertGreaterThan(sheet.size.height, 600)
    }

    func testMetalDevelopIfGPUAvailable() {
        guard FilmEngine.shared.device != nil else { return }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160), format: format).image { ctx in
            UIColor(red: 0.46, green: 0.46, blue: 0.46, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        }
        guard let cg = sample.cgImage else {
            XCTFail("Failed to allocate test CGImage")
            return
        }

        let recipe = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "fujifilm_reala_ace_negs"))
        let out = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 240, applyCrop: true)
        XCTAssertNotNil(out)
        XCTAssertEqual(Int(out?.size.width ?? 0), 240)
    }
}
