import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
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
    var reserved1: Float = 0.0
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
    private let halExtractPSO: MTLComputePipelineState?
    private let halBlurHPSO: MTLComputePipelineState?
    private let halBlurVPSO: MTLComputePipelineState?
    private let developPSO: MTLComputePipelineState?

    private var textureCache: CVMetalTextureCache?
    private let ciContext: CIContext
    private let linearSRGB = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    private let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private let viewXYZBuf: MTLBuffer?

    private struct FilmBuffers {
        let curves: MTLBuffer
        let channelD: MTLBuffer
        let baseD: MTLBuffer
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

    private var liveExpTex: MTLTexture?
    private var liveHalA: MTLTexture?
    private var liveHalB: MTLTexture?

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.queue = dev?.makeCommandQueue()
        if let dev {
            self.ciContext = CIContext(
                mtlDevice: dev,
                options: [
                    .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                    .workingFormat: CIFormat.RGBAh
                ]
            )
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &textureCache)
            let lib = dev.makeDefaultLibrary()
            self.exposePSO = lib?.makeFunction(name: "agxExpose").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halExtractPSO = lib?.makeFunction(name: "agxHalationExtract").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halBlurHPSO = lib?.makeFunction(name: "agxHalationBlurH").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.halBlurVPSO = lib?.makeFunction(name: "agxHalationBlurV").flatMap { try? dev.makeComputePipelineState(function: $0) }
            self.developPSO = lib?.makeFunction(name: "agxDevelopAndPrint").flatMap { try? dev.makeComputePipelineState(function: $0) }
            let viewData = FilmPack.shared.viewXYZMatrix
            self.viewXYZBuf = dev.makeBuffer(bytes: viewData, length: viewData.count * MemoryLayout<Float>.stride, options: .storageModeShared)
        } else {
            self.ciContext = CIContext()
            self.exposePSO = nil
            self.halExtractPSO = nil
            self.halBlurHPSO = nil
            self.halBlurVPSO = nil
            self.developPSO = nil
            self.viewXYZBuf = nil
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
            target = sourceWidth >= sourceHeight ? aspect.landscapeRatio : (1.0 / aspect.landscapeRatio)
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

        encodePipeline(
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
    func loadSourceTexture(url: URL, maxDimension: Int? = nil) -> DecodedSourceTexture? {
        guard let device, let queue else { return nil }
        let isDNG = url.pathExtension.lowercased() == "dng"

        if isDNG, let rawFilter = CIRAWFilter(imageURL: url) {
            rawFilter.boostAmount = 0.0
            rawFilter.boostShadowAmount = 0.0
            rawFilter.isDraftModeEnabled = false
            rawFilter.extendedDynamicRangeAmount = 1.0
            if var ciRaw = rawFilter.outputImage {
                let origExtent = ciRaw.extent
                if let maxDim = maxDimension, max(origExtent.width, origExtent.height) > CGFloat(maxDim) {
                    let scale = CGFloat(maxDim) / max(origExtent.width, origExtent.height)
                    ciRaw = ciRaw.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }
                let extent = ciRaw.extent.integral
                let w = max(1, Int(extent.width))
                let h = max(1, Int(extent.height))

                // Normalize origin to (0,0) and flip vertically so CoreImage bottom-left matches Metal top-left
                let normalized = ciRaw
                    .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
                    .transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -CGFloat(h)))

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

                    // Create a tone-mapped sRGB preview for "Hold to Compare Original"
                    let origPreview: UIImage?
                    if let cgPreview = ciContext.createCGImage(
                        ciRaw.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y)),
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
        guard let cg = loadSourceCGImage(url: url),
              let tex = makeTexture(from: cg, device: device) else {
            return nil
        }
        return DecodedSourceTexture(texture: tex, isLinearFloat: false, previewUIImage: UIImage(cgImage: cg))
    }

    /// Develops an already-decoded GPU texture (including 16-bit linear float ProRAW!) through Metal.
    func developTexture(
        _ source: DecodedSourceTexture,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true
    ) -> UIImage? {
        guard let device, let queue else { return source.previewUIImage }

        let srcW = source.texture.width
        let srcH = source.texture.height
        let crop = applyCrop && !recipe.post.originalAspect
            ? Self.cropRect(sourceWidth: srcW, sourceHeight: srcH, aspect: recipe.aspectRatio)
            : SIMD4<Float>(0, 0, 1, 1)

        var outW = max(1, Int(round(Float(srcW) * crop.z)))
        var outH = max(1, Int(round(Float(srcH) * crop.w)))
        if let maxDim = maxDimension, max(outW, outH) > maxDim {
            let scale = Double(maxDim) / Double(max(outW, outH))
            outW = max(1, Int(round(Double(outW) * scale)))
            outH = max(1, Int(round(Double(outH) * scale)))
        }

        guard let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba8Unorm, device: device),
              let cb = queue.makeCommandBuffer() else {
            return source.previewUIImage
        }

        encodePipeline(
            input: source.texture,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: source.isLinearFloat,
            applyCrop: applyCrop,
            grainSeed: 1.0,
            useLivePool: false
        )
        cb.commit()
        cb.waitUntilCompleted()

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
    func loadSourceCGImage(url: URL) -> CGImage? {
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
        if let decoded = loadSourceTexture(url: url, maxDimension: maxDimension) {
            return developTexture(decoded, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
        }
        guard let cg = loadSourceCGImage(url: url) else { return nil }
        return develop(image: cg, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
    }

    /// End-to-end 16-bit ProRAW float -> 16-bit uncompressed archival TIFF export (zero 8-bit loss!).
    func exportTIFF16(url: URL, recipe: DevelopRecipe) -> Data? {
        guard let device, let queue,
              let source = loadSourceTexture(url: url, maxDimension: nil) else { return nil }
        let srcW = source.texture.width
        let srcH = source.texture.height
        let crop = recipe.post.originalAspect ? SIMD4<Float>(0,0,1,1) : Self.cropRect(sourceWidth: srcW, sourceHeight: srcH, aspect: recipe.aspectRatio)
        let outW = max(1, Int(round(Float(srcW) * crop.z)))
        let outH = max(1, Int(round(Float(srcH) * crop.w)))

        guard let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba16Unorm, device: device),
              let cb = queue.makeCommandBuffer() else { return nil }

        encodePipeline(
            input: source.texture,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: source.isLinearFloat,
            applyCrop: true,
            grainSeed: 1.0,
            useLivePool: false
        )
        cb.commit()
        cb.waitUntilCompleted()

        guard let ciImg = CIImage(mtlTexture: outTex, options: [.colorSpace: srgbSpace]) else {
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
        useLivePool: Bool
    ) {
        guard let device,
              let exposePSO, let halExtractPSO, let halBlurHPSO, let halBlurVPSO, let developPSO,
              let viewXYZBuf else { return }

        let pack = FilmPack.shared
        let film = pack.film(id: recipe.filmId)
        let paper = pack.paper(id: recipe.paperId)
        let cal = film.calibration(for: paper.id)

        guard let fBufs = buffers(for: film, device: device),
              let pBufs = buffers(for: paper, device: device) else { return }

        let totalC = max(0, cal.cmy[0] + recipe.enlargerCyan)
        let totalM = max(0, cal.cmy[1] + recipe.enlargerMagenta)
        let totalY = max(0, cal.cmy[2] + recipe.enlargerYellow)
        var filteredSPD = [Float](repeating: 0, count: 41)
        for w in 0..<41 {
            let d = totalC * pack.dichroicCMY[w * 3 + 0]
                  + totalM * pack.dichroicCMY[w * 3 + 1]
                  + totalY * pack.dichroicCMY[w * 3 + 2]
            filteredSPD[w] = pack.enlargerSPD[w] * pow(10.0, -d)
        }
        guard let enlargerBuf = device.makeBuffer(
            bytes: filteredSPD,
            length: filteredSPD.count * MemoryLayout<Float>.stride,
            options: .storageModeShared
        ) else { return }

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

        var uniforms = FilmUniforms(
            exposureGain: pow(2.0, recipe.exposureEV),
            wbGainR: wb.x,
            wbGainG: wb.y,
            wbGainB: wb.z,
            expMatRow0: SIMD4(m[0], m[1], m[2], 0),
            expMatRow1: SIMD4(m[3], m[4], m[5], 0),
            expMatRow2: SIMD4(m[6], m[7], m[8], 0),
            filmLogEMin: film.logEMin,
            filmLogEMax: film.logEMax,
            slideExpOffset: film.slideExpOffset,
            isSlide: film.isSlide ? 1 : 0,
            isBW: film.isBW ? 1 : 0,
            isLinearInput: isLinearInput ? 1 : 0,
            halationStrength: recipe.halation,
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
            styleMix: min(1, max(0, recipe.styleStrength / 100)),
            reserved1: 0
        )

        let halW = max(16, outW / 4)
        let halH = max(16, outH / 4)

        let expTex: MTLTexture
        let halA: MTLTexture
        let halB: MTLTexture
        if useLivePool {
            if liveExpTex?.width != outW || liveExpTex?.height != outH {
                liveExpTex = makeStorageTexture(width: outW, height: outH, format: .rgba16Float, device: device)
                liveHalA = makeStorageTexture(width: halW, height: halH, format: .rgba16Float, device: device)
                liveHalB = makeStorageTexture(width: halW, height: halH, format: .rgba16Float, device: device)
            }
            guard let eT = liveExpTex, let hA = liveHalA, let hB = liveHalB else { return }
            expTex = eT; halA = hA; halB = hB
        } else {
            guard let eT = makeStorageTexture(width: outW, height: outH, format: .rgba16Float, device: device),
                  let hA = makeStorageTexture(width: halW, height: halH, format: .rgba16Float, device: device),
                  let hB = makeStorageTexture(width: halW, height: halH, format: .rgba16Float, device: device) else { return }
            expTex = eT; halA = hA; halB = hB
        }

        let post = recipe.post.metalValues
        // Pass 1: Linearize / Ingest 16-bit Float ProRAW & Expose
        if let enc = commandBuffer.makeComputeCommandEncoder() {
            enc.setComputePipelineState(exposePSO)
            enc.setTexture(input, index: 0)
            enc.setTexture(expTex, index: 1)
            enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            post.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 1) }
            dispatch(enc, pso: exposePSO, width: outW, height: outH)
            enc.endEncoding()
        }

        // Pass 2: Physical Optical Halation Scatter scaled by Film Gauge (18mm/35mm/120/4x5)
        if recipe.halation > 0.001 && !recipe.post.neutralBase && recipe.styleStrength > 0 {
            if let enc = commandBuffer.makeComputeCommandEncoder() {
                enc.setComputePipelineState(halExtractPSO)
                enc.setTexture(expTex, index: 0)
                enc.setTexture(halA, index: 1)
                enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
                dispatch(enc, pso: halExtractPSO, width: halW, height: halH)
                enc.endEncoding()
            }
            if let enc = commandBuffer.makeComputeCommandEncoder() {
                enc.setComputePipelineState(halBlurHPSO)
                enc.setTexture(halA, index: 0)
                enc.setTexture(halB, index: 1)
                enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
                dispatch(enc, pso: halBlurHPSO, width: halW, height: halH)
                enc.endEncoding()
            }
            if let enc = commandBuffer.makeComputeCommandEncoder() {
                enc.setComputePipelineState(halBlurVPSO)
                enc.setTexture(halB, index: 0)
                enc.setTexture(halA, index: 1)
                enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
                dispatch(enc, pso: halBlurVPSO, width: halW, height: halH)
                enc.endEncoding()
            }
        }

        // Pass 3: 41-Wavelength Spectral Development + Enlarger Printing + Perceptual Gamut Compression
        if let enc = commandBuffer.makeComputeCommandEncoder() {
            enc.setComputePipelineState(developPSO)
            enc.setTexture(expTex, index: 0)
            enc.setTexture(halA, index: 1)
            enc.setTexture(output, index: 2)
            enc.setTexture(input, index: 3)
            enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            enc.setBuffer(fBufs.curves, offset: 0, index: 1)
            enc.setBuffer(fBufs.channelD, offset: 0, index: 2)
            enc.setBuffer(fBufs.baseD, offset: 0, index: 3)
            enc.setBuffer(enlargerBuf, offset: 0, index: 4)
            enc.setBuffer(pBufs.sens, offset: 0, index: 5)
            enc.setBuffer(pBufs.curves, offset: 0, index: 6)
            enc.setBuffer(pBufs.channelD, offset: 0, index: 7)
            enc.setBuffer(pBufs.baseD, offset: 0, index: 8)
            enc.setBuffer(viewXYZBuf, offset: 0, index: 9)
            post.withUnsafeBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 10) }
            dispatch(enc, pso: developPSO, width: outW, height: outH)
            enc.endEncoding()
        }
    }

    private func dispatch(_ enc: MTLComputeCommandEncoder, pso: MTLComputePipelineState, width: Int, height: Int) {
        let w = pso.threadExecutionWidth
        let h = max(1, pso.maxTotalThreadsPerThreadgroup / w)
        let tgSize = MTLSize(width: w, height: h, depth: 1)
        let gridSize = MTLSize(width: width, height: height, depth: 1)
        enc.dispatchThreads(gridSize, threadsPerThreadgroup: tgSize)
    }

    private func buffers(for film: FilmStock, device: MTLDevice) -> FilmBuffers? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = filmBufCache[film.id] { return cached }
        guard let c = device.makeBuffer(bytes: film.densityCurves, length: film.densityCurves.count * 4, options: .storageModeShared),
              let d = device.makeBuffer(bytes: film.channelDensity, length: film.channelDensity.count * 4, options: .storageModeShared),
              let b = device.makeBuffer(bytes: film.baseDensity, length: film.baseDensity.count * 4, options: .storageModeShared) else {
            return nil
        }
        let bufs = FilmBuffers(curves: c, channelD: d, baseD: b)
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

    private func makeStorageTexture(width: Int, height: Int, format: MTLPixelFormat, device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    private func makeTexture(from cgImage: CGImage, device: MTLDevice) -> MTLTexture? {
        let w = cgImage.width
        let h = cgImage.height
        let bytesPerRow = w * 4
        var raw = [UInt8](repeating: 0, count: bytesPerRow * h)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: srgbSpace, bitmapInfo: info) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw, bytesPerRow: bytesPerRow)
        return tex
    }

    private func makeUIImage(from texture: MTLTexture) -> UIImage? {
        let w = texture.width
        let h = texture.height
        let bytesPerRow = w * 4
        var raw = [UInt8](repeating: 0, count: bytesPerRow * h)
        texture.getBytes(&raw, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(raw) as CFData),
              let cg = CGImage(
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
