import Foundation

/// Physical aspect ratios modeled after classic 35mm, medium-format, and panoramic film cameras.
enum FilmAspectRatio: String, Codable, CaseIterable, Identifiable {
    case full35 = "3:2"
    case fourThree = "4:3"
    case square6x6 = "6×6"
    case xpan = "65:24"

    var id: String { rawValue }

    /// Landscape width / height ratio; inverted automatically for portrait shots.
    var landscapeRatio: Double {
        switch self {
        case .full35: 3.0 / 2.0
        case .fourThree: 4.0 / 3.0
        case .square6x6: 1.0
        case .xpan: 65.0 / 24.0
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

    var aspectRatio: FilmAspectRatio = .full35
    var showDateImprint: Bool = false

    static func defaults(for stock: FilmStock) -> DevelopRecipe {
        var r = DevelopRecipe()
        r.filmId = stock.id
        r.paperId = stock.defaultPaper
        r.halation = stock.defaultHalation
        r.grain = stock.defaultGrain
        r.dirCoupler = stock.isBW ? 0.0 : (stock.isSlide ? 0.35 : 0.70)
        return r
    }

    /// Switches film stock while preserving user exposure/WB/crop and updating stock-authentic defaults.
    mutating func selectFilm(_ stock: FilmStock) {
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
