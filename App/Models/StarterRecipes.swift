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
            edit(&r)
            result.append(DarkroomPreset(id:UUID(),name:name,createdAt:Date(),recipe:r,note:guide))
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
        add("影院宽银幕","fujifilm_eterna_250d_negs",78,"低反差、暗部偏青，自动裁成宽银幕。适合有纵深的街景。") {
            $0.aspectRatio = .xpan; $0.post.contrast = -0.14; $0.post.grading[0] = [0.49,0.16,0.03]; $0.post.saturation = -0.08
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
