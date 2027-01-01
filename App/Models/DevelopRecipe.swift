import Foundation

/// Physical aspect ratios modeled after classic 35mm, medium-format, and panoramic film cameras.
enum FilmAspectRatio: String, Codable, CaseIterable, Identifiable {
    case full35 = "3:2"
    case fourThree = "4:3"
    case square6x6 = "6×6"
    case rbPortrait = "6:7"
    case rbLandscape = "7:6"
    case xpan = "65:24"

    var id: String { rawValue }

    /// Landscape width / height ratio; inverted automatically for portrait shots.
    var landscapeRatio: Double {
        switch self {
        case .full35: 3.0 / 2.0
        case .fourThree: 4.0 / 3.0
        case .square6x6: 1.0
        case .rbPortrait: 6.0 / 7.0
        case .rbLandscape: 7.0 / 6.0
        case .xpan: 65.0 / 24.0
        }
    }
}

/// Physical film negative gauge (millimetres) — physically scales silver-halide grain size & halation spread.
enum FilmGauge: String, Codable, CaseIterable, Identifiable {
    case halfFrame = "half_frame"
    case mm35 = "35mm"
    case medium120 = "120"
    case large4x5 = "4x5"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .halfFrame: "半格 18mm"
        case .mm35: "135 全画幅"
        case .medium120: "120 中画幅"
        case .large4x5: "4×5 大画幅"
        }
    }

    var shortLabel: String {
        switch self {
        case .halfFrame: "18mm"
        case .mm35: "135"
        case .medium120: "120"
        case .large4x5: "4×5"
        }
    }

    /// Grain amplitude multiplier relative to standard 36mm 135 full-frame negative.
    var grainMultiplier: Float {
        switch self {
        case .halfFrame: 1.48
        case .mm35: 1.00
        case .medium120: 0.62
        case .large4x5: 0.36
        }
    }

    /// Physical grain clump pixel scale relative to 135 full-frame.
    var grainSizeScale: Float {
        switch self {
        case .halfFrame: 1.38
        case .mm35: 1.00
        case .medium120: 0.72
        case .large4x5: 0.52
        }
    }

    /// Halation scatter radius multiplier relative to 36mm frame width.
    var halationRadiusScale: Float {
        switch self {
        case .halfFrame: 1.45
        case .mm35: 1.00
        case .medium120: 0.68
        case .large4x5: 0.42
        }
    }

    var hasSprockets: Bool {
        self == .halfFrame || self == .mm35
    }
}

/// Output imaging pipeline mode for developed silver-halide film.
enum FilmRenderMode: String, Codable, CaseIterable, Identifiable {
    case darkroomPrint = "darkroom_print"
    case negativeScan = "negative_scan"
    case modernFilm = "modern_film"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .darkroomPrint: "暗房印相"
        case .negativeScan: "现代扫描"
        case .modernFilm: "现代晴光"
        }
    }

    var guideText: String {
        switch self {
        case .darkroomPrint: "传统放大机与 RA-4 相纸印相，保留浓厚暗房反差与相纸纸基调性。"
        case .negativeScan: "41 波段光学底片扫描（Frontier / Noritsu 风格），跳过高反差相纸，保留完整负片宽容度与自然草木天空。"
        case .modernFilm: "41 波段光学底片扫描结合边缘保护暗房宽容度，专为手机压缩照片优化：晴天通透轻盈、日落晚霞不发灰。"
        }
    }

    var metalCode: Float {
        switch self {
        case .darkroomPrint: 0
        case .negativeScan: 1
        case .modernFilm: 2
        }
    }
}

/// Non-destructive darkroom development recipe stored alongside each captured or imported frame.
struct DevelopRecipe: Codable, Equatable {
    var filmId: String = "kodak_portra_400"
    var paperId: String = "kodak_portra_endura"

    /// Camera exposure compensation in stops (-3.0 .. +3.0 EV).
    var exposureEV: Float = 0.0
    /// White balance temperature in Kelvin (2500 .. 10000K; 5500K neutral daylight).
    var temperatureK: Float = 5500.0
    /// Green <-> Magenta tint (-1.0 .. +1.0).
    var tint: Float = 0.0

    /// Dichroic enlarger filtration shifts (-0.60 .. +0.60 optical density).
    var enlargerCyan: Float = 0.0
    var enlargerMagenta: Float = 0.0
    var enlargerYellow: Float = 0.0

    /// Paper print exposure fine-tuning (-1.5 .. +1.5 stops) & contrast grade (0.7 .. 1.4).
    var printExposureEV: Float = 0.0
    var paperContrast: Float = 1.0

    /// Physical optical halation intensity (0.0 .. 1.5).
    var halation: Float = 0.14
    /// Physical density-modulated silver-halide grain (0.0 .. 1.5).
    var grain: Float = 0.55
    /// DIR chemical coupler inter-layer color enhancement (0.0 .. 1.5).
    var dirCoupler: Float = 0.70

    /// Physical film gauge (Half-frame / 135 / 120 / 4x5) controlling physical grain & halation radius.
    var filmGauge: FilmGauge = .mm35
    /// Perceptual gamut compression (0.0 .. 1.0) preventing clipping/hue twists on neon & extreme highlights.
    var gamutCompression: Float = 0.70
    /// Optical darkroom local latitude / Dodge & Burn dynamic range preservation (0.0 .. 1.0).
    var latitude: Float = 0.0
    /// Chromaticity fidelity across paper print highlight toe & foliage (0.0 .. 1.0).
    var highlightChroma: Float = 0.0
    /// Output imaging pipeline mode (Darkroom Print / Modern Negative Scan / Modern Film).
    var renderMode: FilmRenderMode = .darkroomPrint

    var aspectRatio: FilmAspectRatio = .full35
    var showDateImprint: Bool = false
    var showFilmBorder: Bool = false

    /// Display-referred mix. Geometry and sampled repairs are shared by the two endpoints.
    var styleStrength: Float = 100
    var post = PostAdjustments()

    init() {}

    /// Backward-compatible Codable decoding so saved v1.0 / v1.1 frames decode seamlessly.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        styleStrength = min(100, max(0, try c.decodeIfPresent(Float.self, forKey: .styleStrength) ?? 100))
        if let restored = try? c.decode(PostAdjustments.self, forKey: .post), restored.validLayout {
            post = restored
        }
        filmId = try c.decodeIfPresent(String.self, forKey: .filmId) ?? "kodak_portra_400"
        paperId = try c.decodeIfPresent(String.self, forKey: .paperId) ?? "kodak_portra_endura"
        exposureEV = try c.decodeIfPresent(Float.self, forKey: .exposureEV) ?? 0.0
        temperatureK = try c.decodeIfPresent(Float.self, forKey: .temperatureK) ?? 5500.0
        tint = try c.decodeIfPresent(Float.self, forKey: .tint) ?? 0.0
        enlargerCyan = try c.decodeIfPresent(Float.self, forKey: .enlargerCyan) ?? 0.0
        enlargerMagenta = try c.decodeIfPresent(Float.self, forKey: .enlargerMagenta) ?? 0.0
        enlargerYellow = try c.decodeIfPresent(Float.self, forKey: .enlargerYellow) ?? 0.0
        printExposureEV = try c.decodeIfPresent(Float.self, forKey: .printExposureEV) ?? 0.0
        paperContrast = try c.decodeIfPresent(Float.self, forKey: .paperContrast) ?? 1.0
        halation = try c.decodeIfPresent(Float.self, forKey: .halation) ?? 0.14
        grain = try c.decodeIfPresent(Float.self, forKey: .grain) ?? 0.55
        dirCoupler = try c.decodeIfPresent(Float.self, forKey: .dirCoupler) ?? 0.70
        filmGauge = try c.decodeIfPresent(FilmGauge.self, forKey: .filmGauge) ?? .mm35
        gamutCompression = try c.decodeIfPresent(Float.self, forKey: .gamutCompression) ?? 0.70
        latitude = min(1, max(0, try c.decodeIfPresent(Float.self, forKey: .latitude) ?? 0.0))
        highlightChroma = min(1, max(0, try c.decodeIfPresent(Float.self, forKey: .highlightChroma) ?? 0.0))
        renderMode = try c.decodeIfPresent(FilmRenderMode.self, forKey: .renderMode) ?? .darkroomPrint
        aspectRatio = try c.decodeIfPresent(FilmAspectRatio.self, forKey: .aspectRatio) ?? .full35
        showDateImprint = try c.decodeIfPresent(Bool.self, forKey: .showDateImprint) ?? false
        showFilmBorder = try c.decodeIfPresent(Bool.self, forKey: .showFilmBorder) ?? false
    }

    static func defaults(for stock: FilmStock) -> DevelopRecipe {
        var r = DevelopRecipe()
        r.filmId = stock.id
        r.paperId = stock.defaultPaper
        r.halation = stock.defaultHalation
        r.grain = stock.defaultGrain
        r.dirCoupler = stock.isBW ? 0.0 : (stock.isSlide ? 0.35 : 0.70)
        return r
    }

    /// Switches film stock while preserving user exposure/WB/crop/gauge and updating stock-authentic defaults.
    mutating func selectFilm(_ stock: FilmStock) {
        post.neutralBase = false
        filmId = stock.id
        paperId = stock.defaultPaper
        halation = stock.defaultHalation
        grain = stock.defaultGrain
        dirCoupler = stock.isBW ? 0.0 : (stock.isSlide ? 0.35 : 0.70)
        enlargerCyan = 0
        enlargerMagenta = 0
        enlargerYellow = 0
        printExposureEV = 0
    }
}

/// User-saved custom darkroom recipe preset stored in the favorites drawer.
struct DarkroomPreset: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let createdAt: Date
    var recipe: DevelopRecipe
    var note: String? = nil
}

/// One frame stored on the Light Table (persists original ProRAW DNG / HEIF + non-destructive recipe).
struct DarkroomFrame: Codable, Identifiable, Equatable {
    let id: UUID
    let capturedAt: Date
    let frameNumber: Int
    let originalFilename: String
    let isProRAW: Bool
    var recipe: DevelopRecipe

    var frameCode: String {
        String(format: "%02dA", frameNumber)
    }
}
