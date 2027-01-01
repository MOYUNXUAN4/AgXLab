import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Metal
import MetalKit
import simd
import UIKit

/// Swift mirror of Metal's `FilmUniforms` struct — exact 16-byte SIMD alignment (14 * 16 = 224 bytes).
struct FilmUniforms {
    var exposureGain: Float = 1
    var wbGainR: Float = 1
    var wbGainG: Float = 1
    var wbGainB: Float = 1

    var expMatRow0: SIMD4<Float> = .zero
    var expMatRow1: SIMD4<Float> = .zero
    var expMatRow2: SIMD4<Float> = .zero

    var filmLogEMin: Float = -3
    var filmLogEMax: Float = 4
    var slideExpOffset: Float = 0
    var isSlide: Int32 = 0

    var isBW: Int32 = 0
    var isLinearInput: Int32 = 0
    var halationStrength: Float = 0.14
    var grainStrength: Float = 0.55

    var paperLogEMin: Float = -3
    var paperLogEMax: Float = 4
    var printExpOffset: Float = 0
    var paperContrast: Float = 1

    var dirStrength: Float = 0.7
    var grainScale: Float = 1.0
    var grainSeed: Float = 1.0
    var halationThreshold: Float = 0.65

    var whiteAdapt: SIMD4<Float> = SIMD4(1, 1, 1, 1)

    var xyzToSRGBRow0: SIMD4<Float> = .zero
    var xyzToSRGBRow1: SIMD4<Float> = .zero
    var xyzToSRGBRow2: SIMD4<Float> = .zero

    var cropRect: SIMD4<Float> = SIMD4(0, 0, 1, 1)

    var halationRadiusScale: Float = 1.0
    var gamutCompress: Float = 0.70
    var styleMix: Float = 1.0
    var latitudeStrength: Float = 0.0
}

/// Swift mirror of Metal's FilmTile. Rectangles contain x, y, width, height.
private struct FilmTile {
    let output: SIMD4<UInt32>
    let exposure: SIMD4<UInt32>
    let halation: SIMD4<UInt32>
    let fullSize: SIMD4<UInt32>

    init(x: Int, y: Int, width: Int, height: Int, fullWidth: Int, fullHeight: Int,
         halationHalo: Int?) {
        output = SIMD4(UInt32(x), UInt32(y), UInt32(width), UInt32(height))
        let halWidth = max(16, fullWidth / 4)
        let halHeight = max(16, fullHeight / 4)
        fullSize = SIMD4(UInt32(fullWidth), UInt32(fullHeight), UInt32(halWidth), UInt32(halHeight))

        guard let halationHalo else {
            exposure = output
            halation = .zero
            return
        }

        func windows(start: Int, count: Int, full: Int, hal: Int) -> (Range<Int>, Range<Int>) {
            // The develop kernel bilinearly samples across two halation texels per axis.
            // Extend that footprint by the blur's support before mapping back to exposure.
            func sampleFloor(_ pixel: Int, source: Int, destination: Int) -> Int {
                Int(floor((Double(pixel) + 0.5) * Double(source) / Double(destination) - 0.5))
            }
            let halStart = max(0, sampleFloor(start, source: hal, destination: full) - halationHalo)
            let halEnd = min(hal, sampleFloor(start + count - 1, source: hal, destination: full) + 2 + halationHalo)
            let expStart = min(start, max(0, sampleFloor(halStart, source: full, destination: hal) - 1))
            let expEnd = max(start + count, min(full, sampleFloor(halEnd - 1, source: full, destination: hal) + 3))
            return (expStart..<expEnd, halStart..<halEnd)
        }

        let (ex, hx) = windows(start: x, count: width, full: fullWidth, hal: halWidth)
        let (ey, hy) = windows(start: y, count: height, full: fullHeight, hal: halHeight)
        exposure = SIMD4(UInt32(ex.lowerBound), UInt32(ey.lowerBound), UInt32(ex.count), UInt32(ey.count))
        halation = SIMD4(UInt32(hx.lowerBound), UInt32(hy.lowerBound), UInt32(hx.count), UInt32(hy.count))
    }
}

/// Decoded source texture ready for Metal spectral processing (16-bit linear float for ProRAW DNG, 8-bit sRGB for HEIF/JPEG).
struct DecodedSourceTexture {
    let texture: MTLTexture
    let isLinearFloat: Bool
    let previewUIImage: UIImage?
}

/// Real-time & full-resolution Apple Metal GPU physical film simulation engine.
final class FilmEngine {
    static let shared = FilmEngine()

    let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let exposePSO: MTLComputePipelineState?
    private let latExtractPSO: MTLComputePipelineState?
    private let latBlurHPSO: MTLComputePipelineState?
    private let latBlurVPSO: MTLComputePipelineState?
    private let halExtractPSO: MTLComputePipelineState?
    private let halBlurHPSO: MTLComputePipelineState?
    private let halBlurVPSO: MTLComputePipelineState?
    private let developPSO: MTLComputePipelineState?

    private var textureCache: CVMetalTextureCache?
    private let ciContext: CIContext
    private let linearSRGB = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    private let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private let viewXYZBuf: MTLBuffer?
    private let scanSensBuf: MTLBuffer?
    private let scanSensTable: [Float]

    private struct FilmBuffers {
        let curves: MTLBuffer
        let channelD: MTLBuffer
        let baseD: MTLBuffer
        let scanCal: MTLBuffer
    }
    private struct PaperBuffers {
        let sens: MTLBuffer
        let curves: MTLBuffer
        let channelD: MTLBuffer
        let baseD: MTLBuffer
    }
    private var filmBufCache: [String: FilmBuffers] = [:]
    private var paperBufCache: [String: PaperBuffers] = [:]
    private let lock = NSLock()
    private var lastEnlarger: (cmy: SIMD3<Float>, buffer: MTLBuffer)?

    // Neither the lamp nor its filters depend on scene pixels. Reuse the immutable
    // buffer until CMY changes, including across live frames and tile passes.
    private func lampBuffer(_ cmy: SIMD3<Float>, device: MTLDevice) -> MTLBuffer? {
        lock.lock()
        defer { lock.unlock() }
        if let lastEnlarger, lastEnlarger.cmy == cmy { return lastEnlarger.buffer }
        let pack = FilmPack.shared
        var filtered = [Float](repeating: 0, count: 41)
        for w in 0..<41 {
            let d = cmy.x * pack.dichroicCMY[w * 3]
                  + cmy.y * pack.dichroicCMY[w * 3 + 1]
                  + cmy.z * pack.dichroicCMY[w * 3 + 2]
            filtered[w] = pack.enlargerSPD[w] * pow(10.0, -d)
        }
        guard let buffer = device.makeBuffer(bytes: filtered, length: filtered.count * MemoryLayout<Float>.stride,
                                             options: .storageModeShared) else { return nil }
        lastEnlarger = (cmy, buffer)
        return buffer
    }

    private struct ScratchTextures {
        let exposure: MTLTexture?
        let halationA: MTLTexture?
        let halationB: MTLTexture?
        let latA: MTLTexture?
        let latB: MTLTexture?
    }

    private var liveScratch: ScratchTextures?

    private static func makeOpticalScannerSensitivity() -> [Float] {
        var r = [Double](repeating: 0, count: 41)
        var g = [Double](repeating: 0, count: 41)
        var b = [Double](repeating: 0, count: 41)
        for w in 0..<41 {
            let wl = 380.0 + Double(w) * 10.0
            r[w] = exp(-0.5 * pow((wl - 635.0) / 22.0, 2))
            g[w] = exp(-0.5 * pow((wl - 535.0) / 20.0, 2))
            b[w] = exp(-0.5 * pow((wl - 450.0) / 18.0, 2))
        }
        let sr = r.reduce(0, +), sg = g.reduce(0, +), sb = b.reduce(0, +)
        var table = [Float](repeating: 0, count: 41 * 3)
        for w in 0..<41 {
            table[w * 3 + 0] = Float(r[w] / sr)
            table[w * 3 + 1] = Float(g[w] / sg)
            table[w * 3 + 2] = Float(b[w] / sb)
        }
        return table
    }

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.queue = dev?.makeCommandQueue()
        let scannerTable = Self.makeOpticalScannerSensitivity()
        self.scanSensTable = scannerTable
        if let dev {
            self.ciContext = CIContext(
                mtlDevice: dev,
                options: [
                    .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                    .workingFormat: CIFormat.RGBAh,
                    .cacheIntermediates: false
                ]
            )
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &textureCache)
            let lib = dev.makeDefaultLibrary()
            self.exposePSO = lib?.makeFunction(name: "agxExpose").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.latExtractPSO = lib?.makeFunction(name: "agxLatitudeExtract").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.latBlurHPSO = lib?.makeFunction(name: "agxLatitudeBlurH").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.latBlurVPSO = lib?.makeFunction(name: "agxLatitudeBlurV").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halExtractPSO = lib?.makeFunction(name: "agxHalationExtract").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halBlurHPSO = lib?.makeFunction(name: "agxHalationBlurH").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halBlurVPSO = lib?.makeFunction(name: "agxHalationBlurV").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.developPSO = lib?.makeFunction(name: "agxDevelopAndPrint").flatMap { try? dev.makeComputePipelineState(function: $0) }
            let viewData = FilmPack.shared.viewXYZMatrix
            self.viewXYZBuf = dev.makeBuffer(bytes: viewData, length: viewData.count * MemoryLayout<Float>.stride, options: .storageModeShared)
            self.scanSensBuf = dev.makeBuffer(bytes: scannerTable, length: scannerTable.count * MemoryLayout<Float>.stride, options: .storageModeShared)
        } else {
            self.ciContext = CIContext()
            self.exposePSO = nil
            self.latExtractPSO = nil
            self.latBlurHPSO = nil
            self.latBlurVPSO = nil
            self.halExtractPSO = nil
            self.halBlurHPSO = nil
            self.halBlurVPSO = nil
            self.developPSO = nil
            self.viewXYZBuf = nil
            self.scanSensBuf = nil
        }
    }

    /// Computes linear RGB white balance multipliers from Kelvin temperature (5500K neutral) and tint.
    static func whiteBalanceGains(kelvin: Float, tint: Float) -> SIMD3<Float> {
        let clampedK = max(2500, min(10000, kelvin))
        let tNorm = (clampedK - 5500.0) / 4500.0
        let r = exp(tNorm * 0.42 + tint * 0.08)
        let g = exp(-tint * 0.16)
        let b = exp(-tNorm * 0.48 + tint * 0.08)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return SIMD3(r / lum, g / lum, b / lum)
    }

    /// Computes normalized crop rectangle for the target aspect ratio.
    static func cropRect(sourceWidth: Int, sourceHeight: Int, aspect: FilmAspectRatio) -> SIMD4<Float> {
        guard sourceWidth > 0, sourceHeight > 0 else { return SIMD4(0, 0, 1, 1) }
        let srcRatio = Double(sourceWidth) / Double(sourceHeight)
        let target: Double
        if aspect == .xpan || aspect == .rbPortrait || aspect == .rbLandscape {
            target = aspect.landscapeRatio
        } else {
            target = sourceWidth > sourceHeight ? aspect.landscapeRatio : (1.0 / aspect.landscapeRatio)
        }
        if abs(srcRatio - target) < 0.005 {
            return SIMD4(0, 0, 1, 1)
        }
        if srcRatio > target {
            let wFrac = Float(target / srcRatio)
            return SIMD4((1 - wFrac) * 0.5, 0, wFrac, 1)
        } else {
            let hFrac = Float(srcRatio / target)
            return SIMD4(0, (1 - hFrac) * 0.5, 1, hFrac)
        }
    }

    /// Renders a live camera CVPixelBuffer directly onto an MTKView drawable texture at 60 FPS.
    func renderLiveFrame(
        pixelBuffer: CVPixelBuffer,
        to drawableTexture: MTLTexture,
        commandBuffer: MTLCommandBuffer,
        recipe: DevelopRecipe
    ) {
        guard let cache = textureCache else { return }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, w, h, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex, let srcTex = CVMetalTextureGetTexture(cvTex) else { return }

        _ = encodePipeline(
            input: srcTex,
            output: drawableTexture,
            commandBuffer: commandBuffer,
            recipe: recipe,
            isLinearInput: false,
            applyCrop: true,
            grainSeed: 1.0,
            useLivePool: true
        )
    }

    /// Loads a file URL directly into a GPU texture:
    /// - Apple ProRAW `.dng` files decode via `CIRAWFilter` straight into **16-bit linear float (`.rgba16Float`)**
    ///   preserving full extended dynamic range (3-4+ stops of highlight headroom!) without any 8-bit truncation.
    /// - Standard HEIF/JPEG files load upright into `.rgba8Unorm`.
    func loadSourceTexture(
        url: URL,
        maxDimension: Int? = nil,
        includeOriginalPreview: Bool = true
    ) -> DecodedSourceTexture? {
        guard let device, let queue else { return nil }
        let isDNG = url.pathExtension.lowercased() == "dng"

        if isDNG, let rawFilter = CIRAWFilter(imageURL: url) {
            rawFilter.boostAmount = 0.0
            rawFilter.boostShadowAmount = 0.0
            rawFilter.isDraftModeEnabled = false
            rawFilter.extendedDynamicRangeAmount = 1.0
            if var ciRaw = rawFilter.outputImage {
                let origExtent = ciRaw.extent
                if let maxDim = maxDimension, maxDim > 0, max(origExtent.width, origExtent.height) > CGFloat(maxDim) {
                    let scale = CGFloat(maxDim) / max(origExtent.width, origExtent.height)
                    ciRaw = ciRaw.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }
                let extent = ciRaw.extent.integral
                let w = max(1, Int(extent.width))
                let h = max(1, Int(extent.height))

                let upright = ciRaw.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
                // Core Image uses a bottom-left origin and Metal uses a top-left origin.
                let normalized = upright.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -CGFloat(h)))

                if let floatTex = makeStorageTexture(width: w, height: h, format: .rgba16Float, device: device),
                   let cb = queue.makeCommandBuffer() {
                    ciContext.render(
                        normalized,
                        to: floatTex,
                        commandBuffer: cb,
                        bounds: CGRect(x: 0, y: 0, width: w, height: h),
                        colorSpace: linearSRGB
                    )
                    cb.commit()
                    cb.waitUntilCompleted()

                    guard cb.status == .completed else { return nil }

                    // Only the editor needs a tone-mapped original for its comparison view.
                    let origPreview: UIImage?
                    if includeOriginalPreview, let cgPreview = ciContext.createCGImage(
                        upright,
                        from: CGRect(x: 0, y: 0, width: w, height: h),
                        format: .RGBA8,
                        colorSpace: srgbSpace
                    ) {
                        origPreview = UIImage(cgImage: cgPreview)
                    } else {
                        origPreview = nil
                    }
                    return DecodedSourceTexture(texture: floatTex, isLinearFloat: true, previewUIImage: origPreview)
                }
            }
        }

        // Standard HEIF / JPEG path (or DNG fallback if CIRAWFilter unavailable on Simulator)
        guard let cg = loadSourceCGImage(url: url, maxDimension: maxDimension),
              let tex = makeTexture(from: cg, device: device) else {
            return nil
        }
        return DecodedSourceTexture(
            texture: tex,
            isLinearFloat: false,
            previewUIImage: includeOriginalPreview ? UIImage(cgImage: cg) : nil
        )
    }

    /// Develops an already-decoded source. Override tileSize to compare tiled and single-tile renders.
    func developTexture(
        _ source: DecodedSourceTexture,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true,
        tileSize: Int? = nil
    ) -> UIImage? {
        guard let device, let queue else { return source.previewUIImage }

        let srcW = source.texture.width
        let srcH = source.texture.height
        let crop = applyCrop && !recipe.post.originalAspect
            ? Self.cropRect(sourceWidth: srcW, sourceHeight: srcH, aspect: recipe.aspectRatio)
            : SIMD4<Float>(0, 0, 1, 1)

        var outW = max(1, Int(round(Float(srcW) * crop.z)))
        var outH = max(1, Int(round(Float(srcH) * crop.w)))
        if let maxDim = maxDimension, maxDim > 0, max(outW, outH) > maxDim {
            let scale = Double(maxDim) / Double(max(outW, outH))
            outW = max(1, Int(round(Double(outW) * scale)))
            outH = max(1, Int(round(Double(outH) * scale)))
        }

        guard let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba8Unorm, device: device),
              let cb = queue.makeCommandBuffer() else {
            return source.previewUIImage
        }

        guard encodePipeline(
            input: source.texture,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: source.isLinearFloat,
            applyCrop: applyCrop,
            grainSeed: 1.0,
            useLivePool: false,
            tileSize: tileSize
        ) else { return source.previewUIImage }
        cb.commit()
        cb.waitUntilCompleted()

        guard cb.status == .completed else { return source.previewUIImage }
        return makeUIImage(from: outTex)
    }

    /// Develops a CGImage through the full Metal spectral pipeline.
    func develop(
        image: CGImage,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true
    ) -> UIImage? {
        guard let device, let tex = makeTexture(from: image, device: device) else {
            return UIImage(cgImage: image)
        }
        let decoded = DecodedSourceTexture(texture: tex, isLinearFloat: false, previewUIImage: UIImage(cgImage: image))
        return developTexture(decoded, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
    }

    /// Loads an upright CGImage fallback from either a `.dng` or standard image file.
    func loadSourceCGImage(url: URL, maxDimension: Int? = nil) -> CGImage? {
        if let maxDimension, maxDimension > 0,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let index = CGImageSourceGetPrimaryImageIndex(source)
            if let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
               let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
               let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
               max(width, height) > maxDimension,
               let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, [
                    kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                    kCGImageSourceCreateThumbnailWithTransform as String: true,
                    kCGImageSourceThumbnailMaxPixelSize as String: maxDimension
               ] as CFDictionary) {
                return thumbnail
            }
        }
        let isDNG = url.pathExtension.lowercased() == "dng"
        if isDNG, let ciRaw = CIFilter(imageURL: url, options: nil)?.outputImage,
           let cg = ciContext.createCGImage(ciRaw, from: ciRaw.extent) {
            return cg
        }
        return UIImage(contentsOfFile: url.path)?.normalizedOrientation().cgImage
    }

    /// Develops a ProRAW DNG (native 16-bit linear float!) or HEIF/JPEG file URL.
    func developFile(
        url: URL,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true
    ) -> UIImage? {
        if let decoded = loadSourceTexture(url: url, maxDimension: maxDimension, includeOriginalPreview: false) {
            return developTexture(decoded, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
        }
        guard let cg = loadSourceCGImage(url: url, maxDimension: maxDimension) else { return nil }
        return develop(image: cg, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
    }

    /// End-to-end 16-bit ProRAW float -> 16-bit uncompressed archival TIFF export (zero 8-bit loss!).
    func exportTIFF16(url: URL, recipe: DevelopRecipe) -> Data? {
        guard let device, let queue,
              let source = loadSourceTexture(url: url, includeOriginalPreview: false) else { return nil }
        let srcW = source.texture.width
        let srcH = source.texture.height
        let crop = recipe.post.originalAspect ? SIMD4<Float>(0,0,1,1) : Self.cropRect(sourceWidth: srcW, sourceHeight: srcH, aspect: recipe.aspectRatio)
        let outW = max(1, Int(round(Float(srcW) * crop.z)))
        let outH = max(1, Int(round(Float(srcH) * crop.w)))

        guard let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba16Unorm, device: device),
              let cb = queue.makeCommandBuffer() else { return nil }

        guard encodePipeline(
            input: source.texture,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: source.isLinearFloat,
            applyCrop: true,
            grainSeed: 1.0,
            useLivePool: false
        ) else { return nil }
        cb.commit()
        cb.waitUntilCompleted()

        guard cb.status == .completed,
              let ciImg = CIImage(mtlTexture: outTex, options: [.colorSpace: srgbSpace]) else {
            return nil
        }
        let flipped = ciImg.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -ciImg.extent.height))
        return ciContext.tiffRepresentation(
            of: flipped,
            format: .RGBA16,
            colorSpace: srgbSpace,
            options: [:]
        )
    }

    // MARK: - Core Metal Encoding

    private func encodePipeline(
        input: MTLTexture,
        output: MTLTexture,
        commandBuffer: MTLCommandBuffer,
        recipe: DevelopRecipe,
        isLinearInput: Bool,
        applyCrop: Bool,
        grainSeed: Float,
        useLivePool: Bool,
        tileSize: Int? = nil
    ) -> Bool {
        guard let device,
              let exposePSO, let halExtractPSO, let halBlurHPSO, let halBlurVPSO, let developPSO,
              let viewXYZBuf else { return false }

        let pack = FilmPack.shared
        let film = pack.film(id: recipe.filmId)
        let paper = pack.paper(id: recipe.paperId)
        let cal = film.calibration(for: paper.id)

        guard let fBufs = buffers(for: film, device: device),
              let pBufs = buffers(for: paper, device: device) else { return false }

        let totalC = max(0, cal.cmy[0] + recipe.enlargerCyan)
        let totalM = max(0, cal.cmy[1] + recipe.enlargerMagenta)
        let totalY = max(0, cal.cmy[2] + recipe.enlargerYellow)
        guard let enlargerBuf = lampBuffer(SIMD3(totalC, totalM, totalY), device: device) else { return false }

        let wb = Self.whiteBalanceGains(kelvin: recipe.temperatureK, tint: recipe.tint)
        let crop = applyCrop && !recipe.post.originalAspect
            ? Self.cropRect(sourceWidth: input.width, sourceHeight: input.height, aspect: recipe.aspectRatio)
            : SIMD4<Float>(0, 0, 1, 1)

        let whiteSub = film.isSlide ? film.slideWhiteXYZ : paper.whiteXYZ
        let d65White: [Float] = [0.95047, 1.0, 1.08883]
        let adapt = SIMD4<Float>(
            d65White[0] / max(whiteSub[0], 1e-5),
            d65White[1] / max(whiteSub[1], 1e-5),
            d65White[2] / max(whiteSub[2], 1e-5),
            1
        )

        let m = film.exposureMatrix
        let x2s = pack.xyzToSRGB
        let outW = output.width
        let outH = output.height
        let gauge = recipe.filmGauge

        let styleMix = min(1, max(0, recipe.styleStrength / 100))
        let needsExposure = styleMix > 0
        let needsHalation = needsExposure && recipe.halation > 0.001 && !recipe.post.neutralBase
        let useScanMode = !film.isSlide && recipe.renderMode != .darkroomPrint && scanSensBuf != nil
        let rawLatitude = min(1, max(0, recipe.latitude))
        let latitude = recipe.renderMode == .modernFilm ? max(rawLatitude, 0.85) : rawLatitude
        let highlightChroma = min(1, max(0, recipe.highlightChroma))
        let needsLatitude = needsExposure && latitude > 0.001 && !recipe.post.neutralBase
            && latExtractPSO != nil && latBlurHPSO != nil && latBlurVPSO != nil
        let latScale = 96.0 / Double(max(1, max(outW, outH)))
        let latW = max(24, Int((Double(outW) * latScale).rounded()))
        let latH = max(24, Int((Double(outH) * latScale).rounded()))

        var uniforms = FilmUniforms(
            exposureGain: pow(2.0, recipe.exposureEV),
            wbGainR: wb.x,
            wbGainG: wb.y,
            wbGainB: wb.z,
            expMatRow0: SIMD4(m[0], m[1], m[2], highlightChroma),
            expMatRow1: SIMD4(m[3], m[4], m[5], useScanMode ? recipe.renderMode.metalCode : 0),
            expMatRow2: SIMD4(m[6], m[7], m[8], 0),
            filmLogEMin: film.logEMin,
            filmLogEMax: film.logEMax,
            slideExpOffset: film.slideExpOffset,
            isSlide: film.isSlide ? 1 : 0,
            isBW: film.isBW ? 1 : 0,
            isLinearInput: isLinearInput ? 1 : 0,
            halationStrength: needsHalation ? recipe.halation : 0,
            grainStrength: recipe.grain * gauge.grainMultiplier,
            paperLogEMin: paper.logEMin,
            paperLogEMax: paper.logEMax,
            printExpOffset: cal.printExpOffset + recipe.printExposureEV * 0.30103,
            paperContrast: recipe.paperContrast,
            dirStrength: recipe.dirCoupler,
            grainScale: max(0.55, (Float(max(outW, outH)) / 1400.0) * gauge.grainSizeScale),
            grainSeed: grainSeed,
            halationThreshold: film.antihalation == "no" ? 0.55 : 0.72,
            whiteAdapt: adapt,
            xyzToSRGBRow0: SIMD4(x2s[0], x2s[1], x2s[2], 0),
            xyzToSRGBRow1: SIMD4(x2s[3], x2s[4], x2s[5], 0),
            xyzToSRGBRow2: SIMD4(x2s[6], x2s[7], x2s[8], 0),
            cropRect: crop,
            halationRadiusScale: gauge.halationRadiusScale,
            gamutCompress: recipe.gamutCompression,
            styleMix: styleMix,
            latitudeStrength: needsLatitude ? latitude : 0
        )

        let halo = needsHalation ? Int(ceil(8 * 1.75 * max(0.30, gauge.halationRadiusScale))) + 1 : nil
        func tiles(side: Int) -> [FilmTile] {
            var result: [FilmTile] = []
            for y in stride(from: 0, to: outH, by: side) {
                for x in stride(from: 0, to: outW, by: side) {
                    result.append(FilmTile(
                        x: x, y: y,
                        width: min(side, outW - x), height: min(side, outH - y),
                        fullWidth: outW, fullHeight: outH, halationHalo: halo
                    ))
                }
            }
            return result
        }

        func makeScratch(for tiles: [FilmTile]) -> ScratchTextures? {
            var expW = 0, expH = 0, halW = 0, halH = 0
            for tile in tiles {
                expW = max(expW, Int(tile.exposure.z))
                expH = max(expH, Int(tile.exposure.w))
                halW = max(halW, Int(tile.halation.z))
                halH = max(halH, Int(tile.halation.w))
            }
            if useLivePool, let liveScratch,
               !needsExposure || (liveScratch.exposure?.width == expW && liveScratch.exposure?.height == expH),
               !needsHalation || (liveScratch.halationA?.width == halW && liveScratch.halationA?.height == halH),
               !needsLatitude || (liveScratch.latA?.width == latW && liveScratch.latA?.height == latH) {
                return liveScratch
            }

            let exposure = needsExposure ? makeStorageTexture(
                width: expW, height: expH, format: .rgba16Float, device: device, storageMode: .private
            ) : nil
            let halationA = needsHalation ? makeStorageTexture(
                width: halW, height: halH, format: .rgba16Float, device: device, storageMode: .private
            ) : nil
            let halationB = needsHalation ? makeStorageTexture(
                width: halW, height: halH, format: .rgba16Float, device: device, storageMode: .private
            ) : nil
            let latA = needsLatitude ? makeStorageTexture(
                width: latW, height: latH, format: .r16Float, device: device, storageMode: .private
            ) : nil
            let latB = needsLatitude ? makeStorageTexture(
                width: latW, height: latH, format: .r16Float, device: device, storageMode: .private
            ) : nil
            guard !needsExposure || exposure != nil,
                  !needsHalation || (halationA != nil && halationB != nil),
                  !needsLatitude || (latA != nil && latB != nil) else { return nil }
            let scratch = ScratchTextures(exposure: exposure, halationA: halationA, halationB: halationB, latA: latA, latB: latB)
            if useLivePool { liveScratch = scratch }
            return scratch
        }

        let defaultSide = useLivePool || outW * outH <= 2_000_000 ? max(outW, outH) : 768
        let firstSide = tileSize.map { max(1, $0) } ?? defaultSide
        var renderTiles = tiles(side: firstSide)
        var allocated = makeScratch(for: renderTiles)
        if allocated == nil && !useLivePool && firstSide > 384 {
            renderTiles = tiles(side: 384)
            allocated = makeScratch(for: renderTiles)
        }
        guard let scratch = allocated else { return false }

        let post = recipe.post.metalValues
        if needsLatitude, let latExtractPSO, let latBlurHPSO, let latBlurVPSO,
           let latA = scratch.latA, let latB = scratch.latB {
            var fullSize = SIMD2<UInt32>(UInt32(outW), UInt32(outH))
            guard let enc = commandBuffer.makeComputeCommandEncoder() else { return false }
            enc.setComputePipelineState(latExtractPSO)
            enc.setTexture(input, index: 0)
            enc.setTexture(latA, index: 1)
            enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            post.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 1) }
            enc.setBytes(&fullSize, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 2)
            dispatch(enc, pso: latExtractPSO, width: latW, height: latH)
            enc.endEncoding()

            for stepValue in [Float(2.2), Float(3.6)] {
                var step = stepValue
                for (pso, src, dst) in [(latBlurHPSO, latA, latB), (latBlurVPSO, latB, latA)] {
                    guard let bEnc = commandBuffer.makeComputeCommandEncoder() else { return false }
                    bEnc.setComputePipelineState(pso)
                    bEnc.setTexture(src, index: 0)
                    bEnc.setTexture(dst, index: 1)
                    bEnc.setBytes(&step, length: MemoryLayout<Float>.stride, index: 0)
                    dispatch(bEnc, pso: pso, width: latW, height: latH)
                    bEnc.endEncoding()
                }
            }
        }

        for var tile in renderTiles {
            if needsExposure, let expTex = scratch.exposure {
                guard let enc = commandBuffer.makeComputeCommandEncoder() else { return false }
                enc.setComputePipelineState(exposePSO)
                enc.setTexture(input, index: 0)
                enc.setTexture(expTex, index: 1)
                enc.setTexture(scratch.latA ?? input, index: 2)
                enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
                post.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 1) }
                enc.setBytes(&tile, length: MemoryLayout<FilmTile>.stride, index: 2)
                dispatch(enc, pso: exposePSO, width: Int(tile.exposure.z), height: Int(tile.exposure.w))
                enc.endEncoding()

                if needsHalation, let a = scratch.halationA, let b = scratch.halationB {
                    let passes = [(halExtractPSO, expTex, a), (halBlurHPSO, a, b), (halBlurVPSO, b, a)]
                    for (pso, source, destination) in passes {
                        guard let enc = commandBuffer.makeComputeCommandEncoder() else { return false }
                        enc.setComputePipelineState(pso)
                        enc.setTexture(source, index: 0)
                        enc.setTexture(destination, index: 1)
                        enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
                        enc.setBytes(&tile, length: MemoryLayout<FilmTile>.stride, index: 1)
                        dispatch(enc, pso: pso, width: Int(tile.halation.z), height: Int(tile.halation.w))
                        enc.endEncoding()
                    }
                }
            }

            guard let enc = commandBuffer.makeComputeCommandEncoder() else { return false }
            enc.setComputePipelineState(developPSO)
            enc.setTexture(scratch.exposure ?? input, index: 0)
            enc.setTexture(scratch.halationA ?? input, index: 1)
            enc.setTexture(output, index: 2)
            enc.setTexture(input, index: 3)
            enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            enc.setBuffer(fBufs.curves, offset: 0, index: 1)
            enc.setBuffer(fBufs.channelD, offset: 0, index: 2)
            enc.setBuffer(fBufs.baseD, offset: 0, index: 3)
            enc.setBuffer(enlargerBuf, offset: 0, index: 4)
            enc.setBuffer(useScanMode ? (scanSensBuf ?? pBufs.sens) : pBufs.sens, offset: 0, index: 5)
            enc.setBuffer(useScanMode ? fBufs.scanCal : pBufs.curves, offset: 0, index: 6)
            enc.setBuffer(pBufs.channelD, offset: 0, index: 7)
            enc.setBuffer(pBufs.baseD, offset: 0, index: 8)
            enc.setBuffer(viewXYZBuf, offset: 0, index: 9)
            post.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 10) }
            enc.setBytes(&tile, length: MemoryLayout<FilmTile>.stride, index: 11)
            dispatch(enc, pso: developPSO, width: Int(tile.output.z), height: Int(tile.output.w))
            enc.endEncoding()
        }
        return true
    }

    private func dispatch(_ enc: MTLComputeCommandEncoder, pso: MTLComputePipelineState, width: Int, height: Int) {
        let w = pso.threadExecutionWidth
        let h = max(1, pso.maxTotalThreadsPerThreadgroup / w)
        let tgSize = MTLSize(width: w, height: h, depth: 1)
        let gridSize = MTLSize(width: width, height: height, depth: 1)
        enc.dispatchThreads(gridSize, threadsPerThreadgroup: tgSize)
    }

    private func scannerCalibration(for film: FilmStock) -> [Float] {
        guard !film.isSlide else { return [0, 0, 0, 1, 1, 1] }
        let span = max(film.logEMax - film.logEMin, 0.001)
        func sampleCurve(_ logE: Float) -> SIMD3<Double> {
            let t = min(1, max(0, (logE - film.logEMin) / span)) * 127.0
            let i0 = min(126, max(0, Int(floor(t))))
            let frac = Double(t - Float(i0))
            let r = Double(film.densityCurves[i0 * 3 + 0]) * (1 - frac) + Double(film.densityCurves[(i0 + 1) * 3 + 0]) * frac
            let g = Double(film.densityCurves[i0 * 3 + 1]) * (1 - frac) + Double(film.densityCurves[(i0 + 1) * 3 + 1]) * frac
            let b = Double(film.densityCurves[i0 * 3 + 2]) * (1 - frac) + Double(film.densityCurves[(i0 + 1) * 3 + 2]) * frac
            return film.isBW ? SIMD3(g, g, g) : SIMD3(r, g, b)
        }
        func scanDensity(at logE: Float) -> SIMD3<Double> {
            let d = sampleCurve(logE)
            var tScan = SIMD3<Double>(repeating: 0)
            for w in 0..<41 {
                let dSpec = Double(film.baseDensity[w])
                    + d.x * Double(film.channelDensity[w * 3 + 0])
                    + d.y * Double(film.channelDensity[w * 3 + 1])
                    + d.z * Double(film.channelDensity[w * 3 + 2])
                let t = pow(10.0, -dSpec)
                tScan.x += Double(scanSensTable[w * 3 + 0]) * t
                tScan.y += Double(scanSensTable[w * 3 + 1]) * t
                tScan.z += Double(scanSensTable[w * 3 + 2]) * t
            }
            return SIMD3(-log10(max(tScan.x, 1e-10)), -log10(max(tScan.y, 1e-10)), -log10(max(tScan.z, 1e-10)))
        }
        let dMid = scanDensity(at: 0.0)
        let dLo = scanDensity(at: -0.6)
        let dHi = scanDensity(at: 0.6)
        let gR = max((dHi.x - dLo.x) / 1.2, 0.25)
        let gG = max((dHi.y - dLo.y) / 1.2, 0.25)
        let gB = max((dHi.z - dLo.z) / 1.2, 0.25)
        return [Float(dMid.x), Float(dMid.y), Float(dMid.z), Float(1.0 / gR), Float(1.0 / gG), Float(1.0 / gB)]
    }

    private func buffers(for film: FilmStock, device: MTLDevice) -> FilmBuffers? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = filmBufCache[film.id] { return cached }
        let cal = scannerCalibration(for: film)
        guard let c = device.makeBuffer(bytes: film.densityCurves, length: film.densityCurves.count * 4, options: .storageModeShared),
              let d = device.makeBuffer(bytes: film.channelDensity, length: film.channelDensity.count * 4, options: .storageModeShared),
              let b = device.makeBuffer(bytes: film.baseDensity, length: film.baseDensity.count * 4, options: .storageModeShared),
              let s = device.makeBuffer(bytes: cal, length: cal.count * 4, options: .storageModeShared) else {
            return nil
        }
        let bufs = FilmBuffers(curves: c, channelD: d, baseD: b, scanCal: s)
        filmBufCache[film.id] = bufs
        return bufs
    }

    private func buffers(for paper: PrintPaper, device: MTLDevice) -> PaperBuffers? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = paperBufCache[paper.id] { return cached }
        guard let s = device.makeBuffer(bytes: paper.sensitivity, length: paper.sensitivity.count * 4, options: .storageModeShared),
              let c = device.makeBuffer(bytes: paper.densityCurves, length: paper.densityCurves.count * 4, options: .storageModeShared),
              let d = device.makeBuffer(bytes: paper.channelDensity, length: paper.channelDensity.count * 4, options: .storageModeShared),
              let b = device.makeBuffer(bytes: paper.baseDensity, length: paper.baseDensity.count * 4, options: .storageModeShared) else {
            return nil
        }
        let bufs = PaperBuffers(sens: s, curves: c, channelD: d, baseD: b)
        paperBufCache[paper.id] = bufs
        return bufs
    }

    private func makeStorageTexture(
        width: Int, height: Int, format: MTLPixelFormat, device: MTLDevice, storageMode: MTLStorageMode = .shared
    ) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = storageMode
        return device.makeTexture(descriptor: desc)
    }

    private func makeTexture(from cgImage: CGImage, device: MTLDevice) -> MTLTexture? {
        let w = cgImage.width
        let h = cgImage.height
        let bytesPerRow = w * 4
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: srgbSpace, bitmapInfo: info),
              let raw = ctx.data else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        withExtendedLifetime(ctx) {
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw, bytesPerRow: bytesPerRow)
        }
        return tex
    }

    private func makeUIImage(from texture: MTLTexture) -> UIImage? {
        let w = texture.width
        let h = texture.height
        let bytesPerRow = w * 4
        let count = bytesPerRow * h
        guard let raw = malloc(count) else { return nil }
        texture.getBytes(raw, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(dataInfo: nil, data: raw, size: count, releaseData: { _, data, _ in
            free(UnsafeMutableRawPointer(mutating: data))
        }) else {
            free(raw)
            return nil
        }

        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let cg = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: bytesPerRow, space: srgbSpace,
                bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg)
    }
}

extension UIImage {
    /// Normalizes EXIF orientation into upright pixel memory before Metal processing.
    func normalizedOrientation() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
