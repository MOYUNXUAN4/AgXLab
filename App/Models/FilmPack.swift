import Foundation
import SwiftUI

/// Open-source CC BY-SA 4.0 / GPL-3.0 spectral film & print paper catalog
/// synced from upstream `spektrafilm`, `SpektraLab`, `Fotufilm`, `Negs`, and `Silverphase`.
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
        case experimental = "experimental"

        var displayName: String {
            switch self {
            case .colorNeg: "彩色负片"
            case .cinema: "电影胶卷"
            case .slide: "正片 / 反转片"
            case .bw: "黑白胶卷"
            case .experimental: "实验 / 特效卷"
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
        case "kodak_portra_400nc_negs": "PORTRA 400NC"
        case "kodak_portra_400vc_negs": "PORTRA 400VC"
        case "kodak_gold_200": "GOLD 200"
        case "kodak_ultramax_400": "ULTRAMAX 400"
        case "kodak_ektar_100": "EKTAR 100"
        case "kodak_kodacolor_100_fotufilm": "KODACOLOR 100"
        case "kodak_aerocolor_2460_fotufilm": "AEROCOLOR"
        case "kodak_aerochrome_1443_fotufilm": "AEROCHROME"
        case "fotufilm_infrared_color_fotufilm": "红外彩色"
        case "cinestill_800t": "800T"
        case "cinestill_400d_fotufilm": "400D"
        case "harman_phoenix_200_fotufilm": "PHOENIX 200"
        case "fujifilm_pro_400h": "PRO 400H"
        case "fujifilm_reala_ace_negs": "REALA ACE"
        case "fujifilm_reala_100_fotufilm": "REALA 100"
        case "fujifilm_reala_500d_fotufilm": "REALA 500D"
        case "fujifilm_pro_160ns_fotufilm": "PRO 160NS"
        case "fujifilm_pro_160c_negs": "PRO 160C"
        case "fujifilm_pro_160s_negs": "PRO 160S"
        case "fujifilm_pro_800z_negs": "PRO 800Z"
        case "fujifilm_c200": "FUJI C200"
        case "fujifilm_xtra_400": "X-TRA 400"
        case "fujifilm_superia_200_fotufilm": "SUPERIA 200"
        case "fujifilm_superia_1600_negs": "SUPERIA 1600"
        case "fujifilm_true_definition_400_negs": "TRUE DEF 400"
        case "fujifilm_provia_100f": "PROVIA 100F"
        case "fujifilm_provia_400f_negs": "PROVIA 400F"
        case "fujifilm_provia_400x_negs": "PROVIA 400X"
        case "fujifilm_astia_100f_fotufilm": "ASTIA 100F"
        case "fujifilm_velvia_50_fotufilm": "VELVIA 50"
        case "fujifilm_velvia_100": "VELVIA 100"
        case "fujifilm_velvia_100f_negs": "VELVIA 100F"
        case "fujifilm_sensia_100_negs": "SENSIA 100"
        case "fujifilm_sensia_200_negs": "SENSIA 200"
        case "fujifilm_sensia_400_negs": "SENSIA 400"
        case "fujifilm_64t_type_ii_negs": "FUJI 64T"
        case "fujifilm_eterna_250_negs": "ETERNA 250"
        case "fujifilm_eterna_250d_negs": "ETERNA 250D"
        case "fujifilm_eterna_400_negs": "ETERNA 400"
        case "fujifilm_eterna_500_fotufilm": "ETERNA 500"
        case "fujifilm_eterna_vivid_160_negs": "ETERNA V160"
        case "fujifilm_eterna_vivid_250d_negs": "ETERNA V250D"
        case "fujifilm_eterna_vivid_500_fotufilm": "ETERNA V500"
        case "fujifilm_f64d_fotufilm": "FUJI F64D"
        case "kodak_ektachrome_100": "E100"
        case "kodak_kodachrome_25_fotufilm": "K25"
        case "kodak_kodachrome_64": "K64"
        case "kodak_kodachrome_200_fotufilm": "K200"
        case "kodak_vision3_50d": "50D"
        case "kodak_vision3_200t": "200T"
        case "kodak_vision3_250d": "250D"
        case "kodak_vision3_500t": "500T"
        case "kodak_verita_200d": "VERITA 200D"
        case "kodak_exr_100t_negs": "EXR 100T"
        case "ilford_hp5_plus_400": "HP5+ 400"
        case "ilford_fp4_plus_fotufilm": "FP4+ 125"
        case "ilford_delta_3200_fotufilm": "DELTA 3200"
        case "kodak_tri_x_400": "TRI-X 400"
        case "kodak_tmax_100": "T-MAX 100"
        case "fujifilm_neopan_acros_100_ii": "ACROS II"
        case "agfa_agfachrome_50_fotufilm": "AGFA 50"
        case "agfa_agfachrome_100_fotufilm": "AGFA 100"
        case "agfa_agfachrome_200_fotufilm": "AGFA 200"
        case "agfa_portrait_xps_160_negs": "AGFA XPS160"
        case "konica_professional_160_negs": "KONICA 160"
        case "lomography_color_100_fotufilm": "LOMO 100"
        case "lomography_lomochrome_metropolis_fotufilm": "METROPOLIS"
        case "lomography_lomochrome_turquoise_fotufilm": "TURQUOISE"
        default: name.uppercased()
        }
    }

    var processTag: String {
        if antihalation == "no" { return "无防光晕" }
        if isSlide { return "E-6 反转片" }
        if isBW { return "黑白负片" }
        if stockCategory == .cinema { return "ECN-2 电影" }
        if stockCategory == .experimental { return "实验特效" }
        return "C-41 彩负"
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
        case "kodak_portra_endura": "柯达 Portra Endura"
        case "kodak_endura_premier": "柯达 Endura Premier"
        case "kodak_supra_endura": "柯达 Supra Endura"
        case "kodak_ultra_endura": "柯达 Ultra Endura"
        case "kodak_ektacolor_edge": "柯达 Ektacolor Edge"
        case "kodak_2383": "柯达 2383 电影拷贝"
        case "kodak_2393": "柯达 2393 电影拷贝"
        case "fujifilm_crystal_archive_typeii": "富士 Crystal II"
        case "ilford_multigrade_iv_rc": "伊尔福 Multigrade IV"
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
