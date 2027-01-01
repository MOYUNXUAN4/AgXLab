import Foundation

extension DarkroomPreset {
    var guideText: String {
        if let note, !note.isEmpty { return note }
        let stock = FilmPack.shared.film(id: recipe.filmId)
        let look = recipe.post.neutralBase ? "中性底色" : stock.shortCode
        return "\(look) · 强度 \(Int(recipe.styleStrength))% · " + (recipe.post.neutralBase ? "跳过胶片和相纸，保留手动调整。" : stock.guideText)
    }

    static func starterRecipes() -> [DarkroomPreset] {
        var result: [DarkroomPreset] = []
        func add(_ name:String, _ film:String, _ amount:Float, _ guide:String, _ edit:(inout DevelopRecipe)->Void) {
            let stock = FilmPack.shared.film(id:film)
            guard stock.id == film else { return }
            var r = DevelopRecipe.defaults(for:stock)
            r.styleStrength = amount
            r.post.originalAspect = true
            edit(&r)
            result.append(DarkroomPreset(id:UUID(),name:name,createdAt:Date(),recipe:r,note:guide))
        }
        add("Lumi 400 · 轻盈柔光","kodak_portra_400",100,"专为手机压缩照片调校的轻盈现代扫描风格：晴天粉蓝天空与鲜活绿草通透轻快、日落蓝粉晚霞柔和细腻、阴影干净无电影偏色。") {
            $0.renderMode = .modernFilm
            $0.exposureEV = -0.14
            $0.temperatureK = 5920
            $0.paperContrast = 1.08
            $0.dirCoupler = 0.45
            $0.latitude = 0.85
            $0.grain = 0.24
            $0.halation = 0.08
            $0.post.saturation = -0.02
            $0.post.vibrance = -0.12
            $0.post.curves[0] = [0.036, 0.185, 0.515, 0.765, 0.895]
            $0.post.mixer = [
                [0, 0.04, 0],
                [0, 0.14, 0],
                [0.04, 0.04, 0.04],
                [0.02, 0.24, 0.05],
                [0.06, -0.06, 0.06],
                [-0.02, -0.10, 0.26],
                [0, 0, 0],
                [0, 0, 0]
            ]
            $0.post.grading[0] = [0.42, 0.04, 0]
        }
        add("现代晴光 · 扫描 400","kodak_portra_400",100,"41 波段光学负片扫描 + 边缘保护暗房宽容度（零后期偏色补丁）：晴天蓝天草地通透轻盈、日落蓝粉晚霞完整保留、暗部树林与建筑细节自然。") {
            $0.renderMode = .modernFilm
            $0.exposureEV = 0.22
            $0.temperatureK = 5700
            $0.paperContrast = 1.04
            $0.dirCoupler = 0.45
            $0.latitude = 0.85
            $0.grain = 0.24
            $0.halation = 0.10
        }
        add("现代扫描 · Portra 400","kodak_portra_400",100,"纯正 Frontier / Noritsu 风格 41 波段光学底片扫描，跳过高反差 RA-4 相纸，适合手机直出压缩照片，完整保留柔润宽容度与自然草木天空。") {
            $0.renderMode = .negativeScan
            $0.exposureEV = 0.0
            $0.temperatureK = 5550
            $0.paperContrast = 0.96
            $0.dirCoupler = 0.45
            $0.grain = 0.28
            $0.halation = 0.10
        }
        add("自然晴光 · 宽容度 400","fujifilm_eterna_250d_negs",85,"暗房局域宽容度与高光保色引擎：日落蓝粉晚霞不发灰、晴天蓝天草地自然通透、树林与建筑阴影细节丰富，无冷暖电影偏色。") {
            $0.paperId = "kodak_ektacolor_edge"
            $0.exposureEV = 0.14
            $0.temperatureK = 5550
            $0.paperContrast = 1.00
            $0.printExposureEV = 0.0
            $0.dirCoupler = 0.45
            $0.latitude = 1.0
            $0.highlightChroma = 0.82
            $0.grain = 0.24
            $0.halation = 0.10
            $0.post.contrast = 0.06
            $0.post.shadows = 0.04
            $0.post.whites = -0.04
            $0.post.blacks = 0.02
            $0.post.vibrance = 0.10
            $0.post.saturation = 0.02
            $0.post.curves[0] = [0.032, 0.255, 0.515, 0.755, 0.895]
            $0.post.mixer = [
                [0, 0.04, 0],
                [0, 0.04, 0],
                [0.05, 0.06, 0.04],
                [0.04, 0.16, 0.05],
                [0.06, 0.04, 0],
                [0, 0.06, 0],
                [0, 0, 0],
                [0, 0, 0]
            ]
        }
        add("澄空落日 · 晴蓝高动态","kodak_portra_400",82,"晴空湛蓝不发白、落日橙霞饱满通透、暗部明亮高动态。晴天蓝天与日落黄昏一卷通用。") {
            $0.paperId = "fujifilm_crystal_archive_typeii"
            $0.exposureEV = 0.34
            $0.temperatureK = 5600
            $0.paperContrast = 0.95
            $0.printExposureEV = -0.10
            $0.dirCoupler = 0.65
            $0.grain = 0.26
            $0.halation = 0.12
            $0.post.contrast = 0.04
            $0.post.highlights = -0.44
            $0.post.shadows = 0.56
            $0.post.whites = -0.08
            $0.post.blacks = -0.24
            $0.post.vibrance = 0.24
            $0.post.saturation = 0.06
            $0.post.curves[0] = [0.012, 0.305, 0.59, 0.79, 0.905]
            $0.post.curves[1] = [0.018, 0.25, 0.50, 0.75, 1.0]
            $0.post.curves[3] = [0.0, 0.25, 0.50, 0.76, 1.0]
            $0.post.mixer = [
                [0, 0.14, -0.02],
                [-0.02, 0.22, -0.02],
                [0.05, 0.08, 0.05],
                [0.07, 0.34, 0.14],
                [0.26, 0.38, -0.20],
                [-0.03, 0.66, -0.30],
                [0, 0, 0],
                [0, 0, 0]
            ]
            $0.post.grading[2] = [0.09, 0.06, 0]
        }
        add("晴日空气 · 高动态 400","kodak_portra_400",76,"明亮通透、高动态宽容度、奶油高光与鲜活绿蓝。适合晴天街拍、日常与旅行直出。") {
            $0.paperId = "fujifilm_crystal_archive_typeii"
            $0.exposureEV = 0.45
            $0.temperatureK = 5650
            $0.paperContrast = 0.96
            $0.printExposureEV = -0.08
            $0.dirCoupler = 0.55
            $0.grain = 0.28
            $0.halation = 0.10
            $0.post.contrast = 0.04
            $0.post.highlights = -0.26
            $0.post.shadows = 0.30
            $0.post.whites = -0.08
            $0.post.blacks = -0.22
            $0.post.vibrance = 0.16
            $0.post.saturation = 0.02
            $0.post.curves[0] = [0.015, 0.275, 0.555, 0.78, 0.90]
            $0.post.curves[1] = [0.015, 0.25, 0.50, 0.75, 1.0]
            $0.post.mixer = [
                [0, 0.04, 0.04],
                [-0.03, 0.06, 0.08],
                [0.02, 0.06, 0.08],
                [0.04, 0.24, 0.14],
                [0.16, 0.06, 0.04],
                [-0.04, 0.22, 0.06],
                [0, 0, 0],
                [0, 0, 0]
            ]
            $0.post.grading[2] = [0.11, 0.07, 0]
        }
        add("奶油晴空 · 明亮人像","kodak_portra_160",72,"肤色暖润通透、暗部轻盈柔和、高光奶油般过渡。适合逆光人像、咖啡馆与晴日扫街。") {
            $0.paperId = "fujifilm_crystal_archive_typeii"
            $0.exposureEV = 0.38
            $0.temperatureK = 5850
            $0.tint = 0.02
            $0.paperContrast = 0.95
            $0.printExposureEV = -0.06
            $0.dirCoupler = 0.48
            $0.filmGauge = .medium120
            $0.grain = 0.22
            $0.halation = 0.12
            $0.post.contrast = -0.02
            $0.post.highlights = -0.30
            $0.post.shadows = 0.28
            $0.post.whites = -0.10
            $0.post.blacks = -0.16
            $0.post.vibrance = 0.12
            $0.post.saturation = -0.02
            $0.post.curves[0] = [0.030, 0.28, 0.555, 0.77, 0.89]
            $0.post.curves[1] = [0.015, 0.25, 0.50, 0.75, 1.0]
            $0.post.mixer = [
                [0, 0.04, 0.04],
                [-0.04, 0.06, 0.12],
                [0.02, 0.04, 0.06],
                [0.04, 0.18, 0.10],
                [0.14, 0.04, 0.04],
                [-0.03, 0.16, 0.06],
                [0, 0, 0],
                [0, 0, 0]
            ]
            $0.post.grading[2] = [0.10, 0.09, 0]
        }
        add("夏木晴朗 · 通透风光","fujifilm_pro_400h",76,"晴空清澈蔚蓝、草木翠绿鲜活、大光比阴影通透。适合夏日园林、建筑与海滨风光。") {
            $0.paperId = "fujifilm_crystal_archive_typeii"
            $0.exposureEV = 0.52
            $0.temperatureK = 5550
            $0.tint = -0.02
            $0.paperContrast = 0.96
            $0.printExposureEV = -0.10
            $0.dirCoupler = 0.55
            $0.filmGauge = .medium120
            $0.grain = 0.25
            $0.halation = 0.08
            $0.post.contrast = 0.06
            $0.post.highlights = -0.28
            $0.post.shadows = 0.34
            $0.post.whites = -0.06
            $0.post.blacks = -0.24
            $0.post.vibrance = 0.20
            $0.post.saturation = 0.04
            $0.post.curves[0] = [0.010, 0.27, 0.55, 0.785, 0.91]
            $0.post.curves[1] = [0.015, 0.25, 0.50, 0.75, 1.0]
            $0.post.mixer = [
                [0, 0.05, 0.02],
                [0, 0.05, 0.06],
                [0.03, 0.08, 0.08],
                [0.05, 0.26, 0.14],
                [0.18, 0.08, 0.06],
                [-0.05, 0.26, 0.06],
                [0, 0, 0],
                [0, 0, 0]
            ]
            $0.post.grading[2] = [0.12, 0.05, 0]
        }
        add("窗边柔光","kodak_portra_400",45,"肤色微暖、阴影柔和。适合窗边人像和自拍，脸太亮可再降曝光。") {
            $0.temperatureK = 5800; $0.post.shadows = 0.22; $0.post.texture = -0.15; $0.grain = 0.22
        }
        add("午后金黄","kodak_gold_200",65,"阳光偏金黄，蓝天稍淡。适合傍晚街角、咖啡店和旅行照。") {
            $0.temperatureK = 6100; $0.post.highlights = -0.18; $0.post.vibrance = 0.12
        }
        add("雨后青绿","fujifilm_reala_ace_negs",55,"压住刺眼的绿，阴影微青。适合雨后的树叶和湿润街道。") {
            $0.temperatureK = 5150; $0.post.mixer[3] = [0.2,-0.14,0.12]; $0.post.grading[0] = [0.48,0.12,0]
        }
        add("蓝调时刻","kodak_vision3_500t",70,"冷蓝天空配暖色灯火。日落后拍城市时，先对最亮的招牌测光。") {
            $0.post.grading[0] = [0.61,0.22,0]; $0.post.grading[2] = [0.09,0.2,0]; $0.post.highlights = -0.32
        }
        add("雪山晴空","fujifilm_provia_100f",65,"蓝色更深，远景轮廓清楚。适合山景和海岸，白云过亮就降高光。") {
            $0.post.dehaze = 0.18; $0.post.highlights = -0.32; $0.post.mixer[5] = [0,0.12,-0.1]
        }
        add("老相册","kodak_portra_160",75,"黑色略灰、颜色偏暖，像褪色的旧照片。适合家庭合影。") {
            $0.post.curves[0] = [0.075,0.29,0.5,0.74,0.95]; $0.post.saturation = -0.18; $0.temperatureK = 6050; $0.grain = 0.6
        }
        add("银灰建筑","fujifilm_neopan_acros_100_ii",100,"细颗粒黑白，突出线条和材质。适合建筑、光影和静物。") {
            $0.post.texture = 0.24; $0.post.contrast = 0.2; $0.grain = 0.16
        }
        add("影院宽银幕","fujifilm_eterna_250d_negs",78,"低反差、暗部偏青，电影感调色。适合有纵深的街景，可在画幅中手动切 65:24。") {
            $0.post.contrast = -0.14; $0.post.grading[0] = [0.49,0.16,0.03]; $0.post.saturation = -0.08
        }
        add("暖灯餐桌","cinestill_400d_fotufilm",48,"减轻暖灯下的黄偏，保留食物的红橙色。适合室内晚餐。") {
            $0.temperatureK = 4650; $0.post.mixer[1] = [0,0.16,0.08]; $0.halation = 0.18
        }
        add("霓虹夜拍 · 800T 强光晕","cinestill_800t",100,"冷色夜景和红色灯晕，附带胶片黑边。拍霓虹灯时试试压低曝光。") {
            $0.temperatureK = 4600; $0.halation = 1.05; $0.showFilmBorder = true
        }
        add("日系空气感 · 120 400H","fujifilm_pro_400h",100,"清淡青绿，曝光提高半档。适合阴天人像、白裙和浅色花朵。") {
            $0.exposureEV = 0.5; $0.filmGauge = .medium120
        }
        add("街头硬调 · HP5+ 黑白","ilford_hp5_plus_400",100,"黑白反差强，颗粒明显。适合街头纪实和有硬阴影的场景。") {
            $0.paperContrast = 1.16; $0.grain = 0.8
        }
        return result
    }
}
