import Foundation
import SwiftUI

/// Open-source CC BY-SA 4.0 spectral film & print paper catalog packed from `spektrafilm` (formerly `agx-emulsion`).
struct FilmPack: Codable {
    let version: Int
    let attribution: String
    let wavelengths: [Float]
    let enlargerSPD: [Float]       // 41
    let dichroicCMY: [Float]       // 41 * 3
    let viewXYZMatrix: [Float]     // 3 * 41 row-major
    let xyzToSRGB: [Float]         // 3 * 3 row-major
    let films: [FilmStock]
    let papers: [PrintPaper]

    static let shared: FilmPack = {
        guard let url = Bundle.main.url(forResource: "FilmPack", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(FilmPack.self, from: data) else {
            fatalError("Missing or corrupt FilmPack.json in app bundle")
        }
        return decoded
    }()

    func film(id: String) -> FilmStock {
        films.first { $0.id == id } ?? films[0]
    }

    func paper(id: String) -> PrintPaper {
        papers.first { $0.id == id } ?? papers[0]
    }

    func compatiblePapers(for film: FilmStock) -> [PrintPaper] {
        guard !film.isSlide else { return [] }
        return papers.filter { $0.isBW == film.isBW }
    }
}

struct PaperCalibration: Codable, Equatable {
    let cmy: [Float]          // [C, M, Y] neutral dichroic densities
    let printExpOffset: Float
}

struct FilmStock: Codable, Identifiable, Equatable {
    enum Category: String, Codable, CaseIterable {
        case colorNeg = "color_neg"
        case cinema = "cinema"
        case slide = "slide"
        case bw = "bw"

        var displayName: String {
            switch self {
            case .colorNeg: "Color Negative"
            case .cinema: "Cinema"
            case .slide: "Slide / Positive"
            case .bw: "Black & White"
            }
        }
    }

    let id: String
    let name: String
    let category: String
    let iso: Int
    let isSlide: Bool
    let isBW: Bool
    let antihalation: String
    let defaultPaper: String
    let defaultHalation: Float
    let defaultGrain: Float
    let accentHex: String
    let exposureMatrix: [Float]    // 3 * 3 row-major
    let logEMin: Float
    let logEMax: Float
    let channelDensity: [Float]    // 41 * 3
    let baseDensity: [Float]       // 41
    let densityCurves: [Float]     // 128 * 3
    let slideExpOffset: Float
    let slideWhiteXYZ: [Float]     // 3
    let paperCalibrations: [String: PaperCalibration]

    var stockCategory: Category {
        Category(rawValue: category) ?? .colorNeg
    }

    var shortCode: String {
        switch id {
        case "kodak_portra_400": "PORTRA 400"
        case "kodak_portra_160": "PORTRA 160"
        case "kodak_portra_800": "PORTRA 800"
        case "kodak_portra_800_push1": "PORTRA 800+1"
        case "kodak_portra_800_push2": "PORTRA 800+2"
        case "kodak_gold_200": "GOLD 200"
        case "kodak_ultramax_400": "ULTRAMAX 400"
        case "kodak_ektar_100": "EKTAR 100"
        case "cinestill_800t": "800T"
        case "fujifilm_pro_400h": "PRO 400H"
        case "fujifilm_c200": "FUJI C200"
        case "fujifilm_xtra_400": "X-TRA 400"
        case "fujifilm_provia_100f": "PROVIA 100F"
        case "fujifilm_velvia_100": "VELVIA 100"
        case "kodak_ektachrome_100": "E100"
        case "kodak_kodachrome_64": "K64"
        case "kodak_vision3_50d": "50D"
        case "kodak_vision3_200t": "200T"
        case "kodak_vision3_250d": "250D"
        case "kodak_vision3_500t": "500T"
        case "kodak_verita_200d": "VERITA 200D"
        case "ilford_hp5_plus_400": "HP5+ 400"
        case "kodak_tri_x_400": "TRI-X 400"
        case "kodak_tmax_100": "T-MAX 100"
        case "fujifilm_neopan_acros_100_ii": "ACROS II"
        default: name.uppercased()
        }
    }

    var accentColor: Color {
        Color(hex: accentHex)
    }

    func calibration(for paperId: String) -> PaperCalibration {
        if let c = paperCalibrations[paperId] { return c }
        if let c = paperCalibrations[defaultPaper] { return c }
        return paperCalibrations.values.first ?? PaperCalibration(cmy: [0, 0.35, 0.35], printExpOffset: 0)
    }
}

struct PrintPaper: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let isBW: Bool
    let logEMin: Float
    let logEMax: Float
    let sensitivity: [Float]       // 41 * 3
    let channelDensity: [Float]    // 41 * 3
    let baseDensity: [Float]       // 41
    let densityCurves: [Float]     // 128 * 3
    let whiteXYZ: [Float]          // 3

    var shortName: String {
        switch id {
        case "kodak_portra_endura": "Portra Endura"
        case "kodak_endura_premier": "Endura Premier"
        case "kodak_supra_endura": "Supra Endura"
        case "kodak_ultra_endura": "Ultra Endura"
        case "kodak_ektacolor_edge": "Ektacolor Edge"
        case "kodak_2383": "Kodak 2383"
        case "kodak_2393": "Kodak 2393"
        case "fujifilm_crystal_archive_typeii": "Fuji Crystal II"
        case "ilford_multigrade_iv_rc": "Ilford Multigrade"
        default: name
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
