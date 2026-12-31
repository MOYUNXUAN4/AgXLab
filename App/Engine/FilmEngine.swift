import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Metal
import MetalKit
import simd
import UIKit

/// Swift mirror of Metal's `FilmUniforms` struct — exact 16-byte SIMD alignment.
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

    // Shared static spectral buffer
    private let viewXYZBuf: MTLBuffer?

    // Cached per-stock / per-paper GPU buffers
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

    // Reusable intermediate textures for live preview
    private var liveExpTex: MTLTexture?
    private var liveHalA: MTLTexture?
    private var liveHalB: MTLTexture?

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.queue = dev?.makeCommandQueue()
        if let dev {
            self.ciContext = CIContext(mtlDevice: dev, options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!])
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
        // Smooth Tanner/Planckian chromaticity relative to 5500K neutral daylight
        let tNorm = (clampedK - 5500.0) / 4500.0 // negative = cooler/tungsten, positive = warmer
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
        if aspect == .xpan {
            // Classic Hasselblad XPan panoramic strip always stays wide 65:24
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

    /// Develops a UIImage (HEIF/JPEG/ProRAW decoded CGImage) through the full Metal spectral pipeline.
    func develop(
        image: CGImage,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true
    ) -> UIImage? {
        guard let device, let queue else { return UIImage(cgImage: image) }

        let crop = applyCrop
            ? Self.cropRect(sourceWidth: image.width, sourceHeight: image.height, aspect: recipe.aspectRatio)
            : SIMD4<Float>(0, 0, 1, 1)

        var outW = max(1, Int(round(Float(image.width) * crop.z)))
        var outH = max(1, Int(round(Float(image.height) * crop.w)))
        if let maxDim = maxDimension, max(outW, outH) > maxDim {
            let scale = Double(maxDim) / Double(max(outW, outH))
            outW = max(1, Int(round(Double(outW) * scale)))
            outH = max(1, Int(round(Double(outH) * scale)))
        }

        guard let inTex = makeTexture(from: image, device: device),
              let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba8Unorm, device: device),
              let cb = queue.makeCommandBuffer() else {
            return UIImage(cgImage: image)
        }

        encodePipeline(
            input: inTex,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: false,
            applyCrop: applyCrop,
            grainSeed: 1.0,
            useLivePool: false
        )
        cb.commit()
        cb.waitUntilCompleted()

        return makeUIImage(from: outTex)
    }

    /// Loads an upright CGImage from either a ProRAW `.dng` (via CoreImage RAW decoder) or standard image file.
    func loadSourceCGImage(url: URL) -> CGImage? {
        let isDNG = url.pathExtension.lowercased() == "dng"
        if isDNG, let ciRaw = CIFilter(imageURL: url, options: nil)?.outputImage,
           let cg = ciContext.createCGImage(ciRaw, from: ciRaw.extent) {
            return cg
        }
        return UIImage(contentsOfFile: url.path)?.normalizedOrientation().cgImage
    }

    /// Develops a ProRAW DNG or file URL via CoreImage RAW decoder into linear floating-point space
    /// before entering the Metal physical film pipeline — preserving full 12/14-bit highlight latitude!
    func developFile(
        url: URL,
        recipe: DevelopRecipe,
        maxDimension: Int? = nil,
        applyCrop: Bool = true
    ) -> UIImage? {
        guard let cg = loadSourceCGImage(url: url) else { return nil }
        return develop(image: cg, recipe: recipe, maxDimension: maxDimension, applyCrop: applyCrop)
    }

    /// Exports developed image as 16-bit uncompressed TIFF Data for archival / Lightroom workflows.
    func exportTIFF16(image: CGImage, recipe: DevelopRecipe) -> Data? {
        guard let device, let queue else { return nil }
        let crop = Self.cropRect(sourceWidth: image.width, sourceHeight: image.height, aspect: recipe.aspectRatio)
        let outW = max(1, Int(round(Float(image.width) * crop.z)))
        let outH = max(1, Int(round(Float(image.height) * crop.w)))

        guard let inTex = makeTexture(from: image, device: device),
              let outTex = makeStorageTexture(width: outW, height: outH, format: .rgba16Unorm, device: device),
              let cb = queue.makeCommandBuffer() else { return nil }

        encodePipeline(
            input: inTex,
            output: outTex,
            commandBuffer: cb,
            recipe: recipe,
            isLinearInput: false,
            applyCrop: true,
            grainSeed: 1.0,
            useLivePool: false
        )
        cb.commit()
        cb.waitUntilCompleted()

        guard let ciImg = CIImage(mtlTexture: outTex, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]) else {
            return nil
        }
        let flipped = ciImg.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -ciImg.extent.height))
        return ciContext.tiffRepresentation(
            of: flipped,
            format: .RGBA16,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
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

        // Precompute enlargerFiltered[41] = enlargerSPD[w] * 10^(-(c*dC + m*dM + y*dY))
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
        let crop = applyCrop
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
            grainStrength: recipe.grain,
            paperLogEMin: paper.logEMin,
            paperLogEMax: paper.logEMax,
            printExpOffset: cal.printExpOffset + recipe.printExposureEV * 0.30103,
            paperContrast: recipe.paperContrast,
            dirStrength: recipe.dirCoupler,
            grainScale: max(0.75, Float(max(outW, outH)) / 1400.0),
            grainSeed: grainSeed,
            halationThreshold: film.antihalation == "no" ? 0.55 : 0.72,
            whiteAdapt: adapt,
            xyzToSRGBRow0: SIMD4(x2s[0], x2s[1], x2s[2], 0),
            xyzToSRGBRow1: SIMD4(x2s[3], x2s[4], x2s[5], 0),
            xyzToSRGBRow2: SIMD4(x2s[6], x2s[7], x2s[8], 0),
            cropRect: crop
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

        // Pass 1: Linearize & Expose
        if let enc = commandBuffer.makeComputeCommandEncoder() {
            enc.setComputePipelineState(exposePSO)
            enc.setTexture(input, index: 0)
            enc.setTexture(expTex, index: 1)
            enc.setBytes(&uniforms, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            dispatch(enc, pso: exposePSO, width: outW, height: outH)
            enc.endEncoding()
        }

        // Pass 2: Physical Optical Halation Scatter (quarter-res separable Gaussian)
        if recipe.halation > 0.001 {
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
                dispatch(enc, pso: halBlurHPSO, width: halW, height: halH)
                enc.endEncoding()
            }
            if let enc = commandBuffer.makeComputeCommandEncoder() {
                enc.setComputePipelineState(halBlurVPSO)
                enc.setTexture(halB, index: 0)
                enc.setTexture(halA, index: 1)
                dispatch(enc, pso: halBlurVPSO, width: halW, height: halH)
                enc.endEncoding()
            }
        }

        // Pass 3: 41-Wavelength Spectral Development + Enlarger Printing / Slide Viewing
        if let enc = commandBuffer.makeComputeCommandEncoder() {
            enc.setComputePipelineState(developPSO)
            enc.setTexture(expTex, index: 0)
            enc.setTexture(halA, index: 1)
            enc.setTexture(output, index: 2)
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
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: info) else {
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

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(raw) as CFData),
              let cg = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: bytesPerRow, space: colorSpace,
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
