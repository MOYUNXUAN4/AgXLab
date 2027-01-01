import XCTest
import simd
@testable import AgXLab

final class AgXLabTests: XCTestCase {

    func testPostLayoutAndPersistence() throws {
        var recipe = DevelopRecipe()
        XCTAssertEqual(recipe.post.metalValues.count, 318)
        XCTAssertEqual(recipe.post.metalValues[29], 0)
        recipe.post.curves[3][2] = 0.7
        recipe.post.mixer[7][2] = -0.4
        recipe.post.grading[2][2] = 0.6
        recipe.post.otherMasks = [LocalAdjustment(exposure: 1, mode: 2)]
        let values = recipe.post.metalValues
        XCTAssertEqual(values[29], 1)
        XCTAssertEqual(values[47], 0.7)
        XCTAssertEqual(values[73], -0.4)
        XCTAssertEqual(values[82], 0.6)
        XCTAssertEqual(values[83], 1)
        XCTAssertEqual(values[89], 1)
        XCTAssertEqual(values[91], 2)
        recipe.post.neutralBase = true
        recipe.post.spots = [CloneSpot()]
        XCTAssertEqual(recipe.post.metalValues[147],1)
        XCTAssertEqual(recipe.post.metalValues[148],1)
        XCTAssertEqual(recipe.post.metalValues[149],0.5)
        let data = try JSONEncoder().encode(recipe)
        XCTAssertEqual(try JSONDecoder().decode(DevelopRecipe.self, from: data), recipe)
        XCTAssertEqual(try JSONDecoder().decode(DevelopRecipe.self, from: Data("{}".utf8)).post, .neutral)
    }

    func testStyleStrengthDefaultsPersistsAndSurvivesFilmSwitch() throws {
        var recipe = DevelopRecipe()
        XCTAssertEqual(recipe.styleStrength, 100)

        let legacy = try JSONDecoder().decode(DevelopRecipe.self, from: Data("{\"filmId\":\"kodak_portra_400\"}".utf8))
        XCTAssertEqual(legacy.styleStrength, 100)

        recipe.styleStrength = 42.5
        let roundTrip = try JSONDecoder().decode(DevelopRecipe.self, from: JSONEncoder().encode(recipe))
        XCTAssertEqual(roundTrip.styleStrength, 42.5, accuracy: 0.001)
        recipe.selectFilm(FilmPack.shared.film(id: "cinestill_800t"))
        XCTAssertEqual(recipe.styleStrength, 42.5, accuracy: 0.001)
    }

    @MainActor
    func testBatchAndUndo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LightTableStore(rootURL:directory)
        var adjusted = DevelopRecipe()
        adjusted.post.vibrance = 0.25
        func frame(_ number:Int, _ recipe:DevelopRecipe) -> DarkroomFrame {
            DarkroomFrame(id:UUID(),capturedAt:Date(),frameNumber:number,originalFilename:"test.heic",isProRAW:false,recipe:recipe)
        }
        let a = frame(1,adjusted), b = frame(2,DevelopRecipe()), c = frame(3,DevelopRecipe())
        store.frames = [a,b,c]
        store.copyDevelopSettings(from:a.id)
        store.pasteDevelopSettings(to:[b.id,c.id])
        XCTAssertEqual(store.frames[1].recipe,adjusted)
        XCTAssertEqual(store.frames[2].recipe,adjusted)
        store.undoLastRecipeSync()
        XCTAssertEqual(store.frames,[a,b,c])
    }

    func testSensorMappingAndLensMirroring() {
        let square = FilmEngine.cropRect(sourceWidth:1200,sourceHeight:1200,aspect:.full35)
        XCTAssertEqual(square.z,2.0/3.0,accuracy:0.001)
        XCTAssertEqual(square.w,1)
        let pt = CGPoint(x:0.25,y:0.75)
        XCTAssertEqual(CameraController.sensorPoint(pt,angle:0,mirrored:true),CGPoint(x:0.75,y:0.75))
        XCTAssertEqual(CameraController.sensorPoint(pt,angle:90,mirrored:true),CGPoint(x:0.75,y:0.25))
        XCTAssertEqual(CameraController.sensorPoint(pt,angle:90,mirrored:false),CGPoint(x:0.75,y:0.75))
        XCTAssertEqual(CameraController.sensorPoint(pt,angle:270,mirrored:false),CGPoint(x:0.25,y:0.25))
    }

    func testGuidesAndStarters() {
        let pack = FilmPack.shared
        XCTAssertTrue(pack.films.allSatisfy { !$0.guideText.isEmpty })
        XCTAssertTrue(pack.papers.allSatisfy { !$0.guideText.isEmpty })
        let presets = DarkroomPreset.starterRecipes()
        XCTAssertEqual(presets.count,20)
        XCTAssertEqual(presets.first?.name, "Lumi 400 · 轻盈柔光")
        XCTAssertEqual(presets.first?.recipe.renderMode, .modernFilm)
        XCTAssertTrue(presets.allSatisfy { !$0.guideText.isEmpty && $0.recipe.post.validLayout && $0.recipe.post.originalAspect })
    }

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

        let ids = Set(pack.films.map(\.id))
        XCTAssertTrue(ids.contains("fujifilm_reala_ace_negs"))
        XCTAssertTrue(ids.contains("fujifilm_eterna_250d_negs"))
        XCTAssertTrue(ids.contains("cinestill_400d_fotufilm"))
        XCTAssertTrue(ids.contains("harman_phoenix_200_fotufilm"))
        XCTAssertTrue(ids.contains("fujifilm_velvia_50_fotufilm"))
        XCTAssertTrue(ids.contains("ilford_delta_3200_fotufilm"))
    }

    func testFilmUniformsAlignmentMatchesMetal() {
        // Metal float4 alignment guarantees 16-byte stride boundaries (14 x 16 = 224 bytes)
        XCTAssertEqual(MemoryLayout<FilmUniforms>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<FilmUniforms>.stride, 224)
    }

    func testDevelopRecipeBackwardCompatibilityAndStockSwitch() throws {
        // Simulate legacy v1.0/v1.1 JSON without new v1.2 fields
        let legacyJSON = """
        {"filmId":"kodak_portra_400","paperId":"kodak_portra_endura","exposureEV":0.5,"temperatureK":5200}
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(DevelopRecipe.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.filmId, "kodak_portra_400")
        XCTAssertEqual(decodedLegacy.filmGauge, .mm35)
        XCTAssertEqual(decodedLegacy.gamutCompression, 0.70, accuracy: 0.001)
        XCTAssertFalse(decodedLegacy.showFilmBorder)

        let portra = FilmPack.shared.film(id: "kodak_portra_400")
        let cinestill = FilmPack.shared.film(id: "cinestill_800t")
        let hp5 = FilmPack.shared.film(id: "ilford_hp5_plus_400")

        var recipe = DevelopRecipe.defaults(for: portra)
        recipe.exposureEV = 0.7
        recipe.filmGauge = .medium120
        recipe.showFilmBorder = true
        recipe.enlargerMagenta = 0.12

        let encoded = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(DevelopRecipe.self, from: encoded)
        XCTAssertEqual(decoded, recipe)

        recipe.selectFilm(cinestill)
        XCTAssertEqual(recipe.filmId, "cinestill_800t")
        XCTAssertGreaterThan(recipe.halation, 0.5)
        XCTAssertEqual(recipe.enlargerMagenta, 0)
        XCTAssertEqual(recipe.exposureEV, 0.7)
        XCTAssertEqual(recipe.filmGauge, .medium120)

        recipe.selectFilm(hp5)
        XCTAssertEqual(recipe.paperId, "ilford_multigrade_iv_rc")
        XCTAssertEqual(recipe.dirCoupler, 0)
    }

    func testPhysicalFilmGaugeScalingAndShutterFormatting() {
        XCTAssertGreaterThan(FilmGauge.halfFrame.grainMultiplier, FilmGauge.mm35.grainMultiplier)
        XCTAssertGreaterThan(FilmGauge.mm35.grainMultiplier, FilmGauge.medium120.grainMultiplier)
        XCTAssertGreaterThan(FilmGauge.medium120.grainMultiplier, FilmGauge.large4x5.grainMultiplier)

        XCTAssertGreaterThan(FilmGauge.halfFrame.halationRadiusScale, FilmGauge.medium120.halationRadiusScale)
        XCTAssertTrue(FilmGauge.mm35.hasSprockets)
        XCTAssertFalse(FilmGauge.medium120.hasSprockets)

        XCTAssertEqual(CameraController.formatShutter(log2Seconds: -7.0), "1/128s")
        XCTAssertEqual(CameraController.formatShutter(log2Seconds: 0.0), "1.0s")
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

        let rbPortrait = FilmEngine.cropRect(sourceWidth: 1200, sourceHeight: 1600, aspect: .rbPortrait)
        XCTAssertEqual(Double(rbPortrait.z) / Double(rbPortrait.w) * (1200.0 / 1600.0), 6.0 / 7.0, accuracy: 0.005)
        XCTAssertEqual(rbPortrait.x, 0, accuracy: 0.001)
        XCTAssertEqual(rbPortrait.y, 0.0625, accuracy: 0.005)

        let rbLandscape = FilmEngine.cropRect(sourceWidth: 1600, sourceHeight: 1200, aspect: .rbLandscape)
        XCTAssertEqual(Double(rbLandscape.z) / Double(rbLandscape.w) * (1600.0 / 1200.0), 7.0 / 6.0, accuracy: 0.005)
        XCTAssertEqual(rbLandscape.x, 0.0625, accuracy: 0.005)
        XCTAssertEqual(rbLandscape.w, 1.0, accuracy: 0.001)

        // Both RB67 gates stay in their named orientation even when the source is rotated.
        let portraitFromLandscape = FilmEngine.cropRect(sourceWidth: 1600, sourceHeight: 1200, aspect: .rbPortrait)
        XCTAssertEqual(Double(portraitFromLandscape.z) / Double(portraitFromLandscape.w) * (1600.0 / 1200.0), 6.0 / 7.0, accuracy: 0.005)
    }

    func testFilmBorderContactSheetAndDateImprintRendering() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400), format: format).image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }

        let stock = FilmPack.shared.film(id: "kodak_portra_400")
        let dated = ContactSheetRenderer.applyDateImprint(to: sample, date: Date())
        XCTAssertEqual(Int(dated.size.width), 600)

        let bordered35 = ContactSheetRenderer.applyFilmBorder(to: dated, stock: stock, gauge: .mm35, frameCode: "01A")
        XCTAssertGreaterThan(bordered35.size.height, dated.size.height)

        let bordered120 = ContactSheetRenderer.applyFilmBorder(to: dated, stock: stock, gauge: .medium120, frameCode: "02A")
        XCTAssertGreaterThan(bordered120.size.height, dated.size.height)
        XCTAssertLessThan(bordered120.size.height, bordered35.size.height)

        let frame = DarkroomFrame(
            id: UUID(),
            capturedAt: Date(),
            frameNumber: 1,
            originalFilename: "test.jpg",
            isProRAW: false,
            recipe: DevelopRecipe.defaults(for: stock)
        )
        let sheet = ContactSheetRenderer.renderContactSheet(items: [(frame, dated)], rollTitle: "TEST ROLL")
        XCTAssertEqual(Int(sheet.size.width), 2400)
        XCTAssertGreaterThan(sheet.size.height, 600)
    }

    @MainActor
    func testUpgradeExistingLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let previous = DarkroomPreset(id:UUID(),name:"自定义",createdAt:Date(),recipe:DevelopRecipe())
        try JSONEncoder().encode([previous]).write(to:root.appendingPathComponent("presets.json"))
        let upgraded = LightTableStore(rootURL:root)
        XCTAssertEqual(upgraded.presets.first,previous)
        XCTAssertEqual(upgraded.presets.count,21)
        upgraded.deletePreset(id:upgraded.presets[1].id)
        XCTAssertEqual(LightTableStore(rootURL:root).presets.count,20)
    }

    @MainActor
    func testPresetPersistence() {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("AgXLabPresetTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = LightTableStore(rootURL: tmpDir)
        let initialCount = store.presets.count
        XCTAssertEqual(initialCount, 20)

        var r = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "fujifilm_eterna_250d_negs"))
        r.filmGauge = .halfFrame
        let saved = store.savePreset(name: "测试电影配方", recipe: r)
        XCTAssertEqual(store.presets.count, initialCount + 1)

        // Reload from disk
        let reloaded = LightTableStore(rootURL: tmpDir)
        XCTAssertTrue(reloaded.presets.contains(where: { $0.id == saved.id && $0.name == "测试电影配方" }))

        reloaded.deletePreset(id: saved.id)
        XCTAssertEqual(reloaded.presets.count, initialCount)
    }

    func testPreviewRate() {
        XCTAssertEqual(PreviewRate.target(thermal: .nominal, lowPower: false, neural: false), 60)
        XCTAssertEqual(PreviewRate.target(thermal: .nominal, lowPower: true, neural: false), 30)
        XCTAssertEqual(PreviewRate.target(thermal: .serious, lowPower: false, neural: false), 30)
        XCTAssertEqual(PreviewRate.target(thermal: .critical, lowPower: true, neural: true), 15)
    }

    func testNightSuppressesNoiseOnFlatDarkPatch() throws {
        guard FilmEngine.shared.device != nil else { throw XCTSkip("Metal unavailable") }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let patch = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { ctx in
            var state: UInt32 = 17
            for y in 0..<64 {
                for x in 0..<64 {
                    state = 1664525 &* state &+ 1013904223
                    UIColor(white: CGFloat(32 + (state >> 27)) / 255, alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        let input = try XCTUnwrap(patch.cgImage)
        func variance(_ amount: Float) throws -> Double {
            var recipe = DevelopRecipe()
            recipe.post.neutralBase = true
            recipe.post.nightDenoise = amount
            let out = try XCTUnwrap(FilmEngine.shared.develop(image: input, recipe: recipe, applyCrop: false)?.cgImage)
            let data = try XCTUnwrap(out.dataProvider?.data)
            let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
            var sum = 0.0, squares = 0.0
            for i in 0..<4096 {
                let value = Double(bytes[i*4])
                sum += value
                squares += value * value
            }
            withExtendedLifetime(data) {}
            return squares / 4096 - pow(sum / 4096, 2)
        }
        let before = try variance(0)
        XCTAssertGreaterThan(before, 1)
        XCTAssertLessThan(try variance(1), before * 0.8)
    }

    func testNightRecipeMigration() throws {
        var post = PostAdjustments()
        post.shadows = 0.35
        let legacy = try JSONEncoder().encode(post)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("nightAmount"))
        var restored = try JSONDecoder().decode(PostAdjustments.self, from: legacy)
        XCTAssertEqual(restored.nightDenoise, 0)
        restored.nightDenoise = 0.7
        let saved = try JSONDecoder().decode(PostAdjustments.self, from: JSONEncoder().encode(restored))
        XCTAssertEqual(saved.metalValues[317], 0.7)
        XCTAssertEqual(saved.shadows, 0.35)
        restored.nightDenoise = 0
        XCTAssertEqual(restored, post)
    }

    func testMetalDevelopWithGamutAndGaugeIfGPUAvailable() {
        guard FilmEngine.shared.device != nil else { return }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160), format: format).image { ctx in
            UIColor(red: 0.95, green: 0.12, blue: 0.85, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        }
        guard let cg = sample.cgImage else {
            XCTFail("Failed to allocate test CGImage")
            return
        }

        var recipe = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "fujifilm_reala_ace_negs"))
        recipe.filmGauge = .halfFrame
        recipe.gamutCompression = 0.85
        let out = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 240, applyCrop: true)
        XCTAssertNotNil(out)
        XCTAssertEqual(Int(out?.size.width ?? 0), 240)
        recipe.post.blacks = 0.4
        recipe.post.whites = -0.6
        recipe.post.curves[1] = [0.2,0.3,0.4,0.5,0.6]
        recipe.post.sharpness = 0.5
        recipe.post.straighten = 12
        recipe.post.activeMask = LocalAdjustment(exposure: -1, mode: 1)
        let edited = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 240, applyCrop: true)
        XCTAssertNotNil(edited)
        XCTAssertNotEqual(edited?.pngData(), out?.pngData())
    }

    func testStyleStrengthBlendsFromNeutralBaseIfGPUAvailable() {
        guard FilmEngine.shared.device != nil else { return }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { ctx in
            UIColor(red: 0.42, green: 0.31, blue: 0.23, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        }
        guard let cg = sample.cgImage else {
            XCTFail("Failed to allocate test CGImage")
            return
        }

        var recipe = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "kodak_portra_400"))
        recipe.post.neutralBase = true
        recipe.post.curves[0] = [0.04, 0.22, 0.51, 0.79, 0.96]
        recipe.post.curves[1] = [0.1, 0.42, 0.72, 0.87, 1.0]
        recipe.post.curves[2] = [0.05, 0.25, 0.55, 0.82, 0.97]
        recipe.grain = 0
        recipe.halation = 0

        recipe.styleStrength = 0
        guard let original = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 128, applyCrop: false)?.cgImage else {
            XCTFail("Failed to render zero style strength")
            return
        }
        recipe.styleStrength = 50
        guard let midpoint = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 128, applyCrop: false)?.cgImage else {
            XCTFail("Failed to render midpoint style strength")
            return
        }
        recipe.styleStrength = 100
        guard let full = FilmEngine.shared.develop(image: cg, recipe: recipe, maxDimension: 128, applyCrop: false)?.cgImage else {
            XCTFail("Failed to render full style strength")
            return
        }

        func meanSRGB(_ image: CGImage) -> SIMD3<Double> {
            let data = UnsafeMutablePointer<UInt8>.allocate(capacity: image.width * image.height * 4)
            defer { data.deallocate() }
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            let context = CGContext(data: data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var total = SIMD3<Double>.zero
            for pixel in 0..<(image.width * image.height) {
                total += SIMD3(Double(data[pixel * 4]), Double(data[pixel * 4 + 1]), Double(data[pixel * 4 + 2])) / 255.0
            }
            return total / Double(image.width * image.height)
        }

        let zero = meanSRGB(original)
        XCTAssertLessThan(simd_length(zero - meanSRGB(cg)), 0.015)
        let half = meanSRGB(midpoint)
        let hundred = meanSRGB(full)
        XCTAssertGreaterThan(simd_length(hundred - zero), 0.04, "Test curves should create a substantial style difference")
        XCTAssertLessThan(simd_length(half - (zero + hundred) * 0.5), 0.035, "50% style should blend approximately halfway in sRGB")
    }

    func testLatitudeAndHighlightChromaPipeline() throws {
        // Backward-compatible decoding defaults to 0.0 for legacy v1.5/v1.6 recipes
        let legacy = try JSONDecoder().decode(DevelopRecipe.self, from: Data("{\"filmId\":\"kodak_portra_400\"}".utf8))
        XCTAssertEqual(legacy.latitude, 0, accuracy: 0.001)
        XCTAssertEqual(legacy.highlightChroma, 0, accuracy: 0.001)

        var encodedRecipe = DevelopRecipe()
        encodedRecipe.latitude = 0.85
        encodedRecipe.highlightChroma = 0.78
        let roundTrip = try JSONDecoder().decode(DevelopRecipe.self, from: JSONEncoder().encode(encodedRecipe))
        XCTAssertEqual(roundTrip.latitude, 0.85, accuracy: 0.001)
        XCTAssertEqual(roundTrip.highlightChroma, 0.78, accuracy: 0.001)

        guard FilmEngine.shared.device != nil else { return }

        // Split twilight test image: top half pastel pink sunset cloud, bottom half dark foliage
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 160), format: format).image { ctx in
            UIColor(red: 0.90, green: 0.75, blue: 0.76, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 80))
            UIColor(red: 0.14, green: 0.16, blue: 0.08, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 80, width: 160, height: 80))
        }
        let cg = try XCTUnwrap(sample.cgImage)

        func regionStats(_ image: CGImage, yRange: Range<Int>) -> (meanRGB: SIMD3<Double>, chroma: Double, luma: Double) {
            let data = UnsafeMutablePointer<UInt8>.allocate(capacity: image.width * image.height * 4)
            defer { data.deallocate() }
            let ctx = CGContext(data: data, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var sum = SIMD3<Double>.zero
            var count = 0
            for y in yRange {
                for x in 20..<(image.width - 20) {
                    let o = (y * image.width + x) * 4
                    sum += SIMD3(Double(data[o]), Double(data[o + 1]), Double(data[o + 2])) / 255.0
                    count += 1
                }
            }
            let mean = sum / Double(max(1, count))
            let chroma = max(mean.x, max(mean.y, mean.z)) - min(mean.x, min(mean.y, mean.z))
            let luma = 0.2126 * mean.x + 0.7152 * mean.y + 0.0722 * mean.z
            return (mean, chroma, luma)
        }

        var baseline = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "kodak_portra_400"))
        baseline.grain = 0
        baseline.halation = 0
        baseline.exposureEV = 0.25
        let baseImg = try XCTUnwrap(FilmEngine.shared.develop(image: cg, recipe: baseline, applyCrop: false)?.cgImage)

        var enhanced = baseline
        enhanced.latitude = 1.0
        enhanced.highlightChroma = 0.82
        let enhImg = try XCTUnwrap(FilmEngine.shared.develop(image: cg, recipe: enhanced, applyCrop: false)?.cgImage)

        let baseSky = regionStats(baseImg, yRange: 10..<60)
        let enhSky = regionStats(enhImg, yRange: 10..<60)
        let baseTrees = regionStats(baseImg, yRange: 100..<150)
        let enhTrees = regionStats(enhImg, yRange: 100..<150)

        XCTAssertGreaterThan(enhSky.chroma, baseSky.chroma + 0.015, "Highlight chroma preservation should prevent pastel sky bleaching")
        XCTAssertLessThan(enhSky.luma, baseSky.luma, "Optical latitude should protect bright twilight sky from highlight clipping")
        XCTAssertGreaterThan(enhTrees.luma, baseTrees.luma + 0.02, "Optical latitude should lift dark shadow foliage")

        // Verify all 3 render modes (Darkroom Print / Negative Scan / Modern Film) + B&W Negative Scan
        XCTAssertEqual(legacy.renderMode, .darkroomPrint)
        var scanRecipe = baseline
        scanRecipe.renderMode = .negativeScan
        let scanImg = try XCTUnwrap(FilmEngine.shared.develop(image: cg, recipe: scanRecipe, applyCrop: false)?.cgImage)
        let scanSky = regionStats(scanImg, yRange: 10..<60)
        let scanTrees = regionStats(scanImg, yRange: 100..<150)
        XCTAssertGreaterThan(scanSky.chroma, baseSky.chroma + 0.015, "Negative Scan should preserve pastel sky chroma better than RA-4 paper print")
        XCTAssertGreaterThan(scanTrees.luma, baseTrees.luma, "Negative Scan should preserve more shadow detail than RA-4 paper print")

        var modernRecipe = scanRecipe
        modernRecipe.renderMode = .modernFilm
        modernRecipe.latitude = 0.85
        let modernImg = try XCTUnwrap(FilmEngine.shared.develop(image: cg, recipe: modernRecipe, applyCrop: false)?.cgImage)
        let modernSky = regionStats(modernImg, yRange: 10..<60)
        let modernTrees = regionStats(modernImg, yRange: 100..<150)
        XCTAssertGreaterThan(modernSky.chroma, baseSky.chroma + 0.015, "Modern Film should keep vivid sky color separation")
        XCTAssertGreaterThan(modernTrees.luma, baseTrees.luma + 0.02, "Modern Film should open shadow foliage detail")

        var bwScan = DevelopRecipe.defaults(for: FilmPack.shared.film(id: "ilford_hp5_plus_400"))
        bwScan.renderMode = .negativeScan
        bwScan.grain = 0
        bwScan.halation = 0
        let bwImg = try XCTUnwrap(FilmEngine.shared.develop(image: cg, recipe: bwScan, applyCrop: false)?.cgImage)
        let bwStats = regionStats(bwImg, yRange: 10..<60)
        XCTAssertLessThan(bwStats.chroma, 0.015, "B&W Negative Scan should remain strictly monochrome")
    }
}
