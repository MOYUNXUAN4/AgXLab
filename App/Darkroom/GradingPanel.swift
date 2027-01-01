import SwiftUI

struct GradingPanel: View {
    let section: String
    @Binding var recipe: DevelopRecipe

    @State private var curveChannel = 0
    @State private var curvePoint: Int?
    @State private var mixerChannel = 0
    @State private var gradingRange = 0

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)
    private let curveNames = ["复合", "红", "绿", "蓝"]
    private let curveColors: [Color] = [.white, .red, .green, .blue]
    private let mixerNames = ["红", "橙", "黄", "绿", "青", "蓝", "紫", "洋红"]
    private let mixerHues: [Double] = [0, 0.083, 0.167, 0.333, 0.5, 0.667, 0.767, 0.867]
    private let gradingNames = ["阴影", "中间调", "高光"]
    private let curveIdentity: [Float] = [0, 0.25, 0.5, 0.75, 1]

    init(section: String, recipe: Binding<DevelopRecipe>) {
        self.section = section
        self._recipe = recipe
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(guideText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                controls
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .id(section)
    }

    private var guideText: String {
        switch section {
        case "光线": return "先用曝光调整整体亮度，再用高光和阴影处理局部明暗。色温向左偏冷、向右偏暖。"
        case "曲线": return "从左到右是暗部、中间调和亮部。向上拖动控制点提亮，也可单独调整红、绿、蓝。"
        case "混色": return "先选一种已有颜色，再调整它的色相、浓淡和明暗。"
        case "分级": return "为阴影、中间调或高光加色。沿色轮选色，离中心越远，颜色越浓。"
        case "效果": return "纹理和清晰度突出质感。去朦胧增强远处反差，暗角调整边缘亮度。"
        case "细节": return "夜景 AI 在手机上先处理暗部噪点，再模拟胶片颗粒。建议从 40% 开始，纹理太软就往回调。"
        case "蒙版": return "用径向选取圆形区域，用线性从一侧渐变。拖动预览定位，羽化让边缘过渡更柔和。"
        case "几何": return "用旋转拉正地平线，用透视修正倾斜的线条。缩放和偏移可重新安排构图。"
        default: return ""
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch section {
        case "光线":
            HStack(spacing: 6) {
                ForEach(FilmRenderMode.allCases) { mode in
                    option(mode.displayName, active: recipe.renderMode == mode) {
                        recipe.renderMode = mode
                        if mode == .modernFilm && recipe.latitude < 0.01 {
                            recipe.latitude = 0.85
                        }
                    }
                }
            }
            Text(recipe.renderMode.guideText)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.58))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            slider("曝光", $recipe.exposureEV, range: -3...3, step: 0.01, format: "%+.2f EV")
            slider("暗房宽容度", $recipe.latitude, range: 0...1)
            slider("高光保色", $recipe.highlightChroma, range: 0...1)
            slider("对比度", $recipe.post.contrast)
            slider("高光", $recipe.post.highlights)
            slider("阴影", $recipe.post.shadows)
            slider("白色", $recipe.post.whites)
            slider("黑色", $recipe.post.blacks)
            slider("色温", $recipe.temperatureK, range: 2500...10000, step: 25, reset: 5500, format: "%.0f K")
            slider("色调", $recipe.tint)
        case "曲线":
            curveControls
        case "混色":
            mixerControls
        case "分级":
            gradingControls
        case "效果":
            slider("自然饱和度", $recipe.post.vibrance)
            slider("饱和度", $recipe.post.saturation)
            slider("纹理", $recipe.post.texture)
            slider("清晰度", $recipe.post.clarity)
            slider("去朦胧", $recipe.post.dehaze)
            slider("暗角", $recipe.post.vignette)
        case "细节":
            slider("夜景 AI 降噪", $recipe.post.nightDenoise, range: 0...1)
            HStack {
                ForEach([0, 40, 70, 100], id: \.self) { amount in
                    option(amount == 0 ? "关闭" : "\(amount)%",
                           active: Int((recipe.post.nightDenoise * 100).rounded()) == amount) {
                        recipe.post.nightDenoise = Float(amount) / 100
                    }
                }
            }
            slider("锐化", $recipe.post.sharpness, range: 0...1)
            slider("明度降噪", $recipe.post.noise, range: 0...1)
            slider("颜色降噪", $recipe.post.colorNoise, range: 0...1)
        case "蒙版":
            maskControls
        case "几何":
            slider("旋转", $recipe.post.straighten, range: -45...45, step: 0.1, format: "%+.1f°")
            slider("缩放", $recipe.post.zoom, range: 1...3, reset: 1, format: "%.2f×")
            slider("水平偏移", $recipe.post.shiftX)
            slider("垂直偏移", $recipe.post.shiftY)
            slider("垂直透视", $recipe.post.vertical)
            slider("水平透视", $recipe.post.horizontal)
        default:
            EmptyView()
        }
    }

    private var curveControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(curveNames.indices, id: \.self) { index in
                    option(curveNames[index], active: curveChannel == index, swatch: curveColors[index]) {
                        curveChannel = index
                        curvePoint = nil
                    }
                }
                Button {
                    recipe.post.curves[curveChannel] = curveIdentity
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(brass)
                        .frame(width: 34, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重置当前曲线")
            }
            curvePlot.frame(height: 156)
        }
    }

    private var curvePlot: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 12
            let width = max(1, proxy.size.width - 2 * inset)
            let height = max(1, proxy.size.height - 2 * inset)
            let values = recipe.post.curves[curveChannel]
            let tint = curveChannel == 0 ? brass : curveColors[curveChannel]

            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.28))
                Canvas { context, _ in
                    var grid = Path()
                    for index in 0...4 {
                        let fraction = CGFloat(index) / 4
                        let x = inset + fraction * width
                        let y = inset + fraction * height
                        grid.move(to: CGPoint(x: x, y: inset))
                        grid.addLine(to: CGPoint(x: x, y: inset + height))
                        grid.move(to: CGPoint(x: inset, y: y))
                        grid.addLine(to: CGPoint(x: inset + width, y: y))
                    }
                    context.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: 1)

                    var diagonal = Path()
                    diagonal.move(to: CGPoint(x: inset, y: inset + height))
                    diagonal.addLine(to: CGPoint(x: inset + width, y: inset))
                    context.stroke(diagonal, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

                    var curve = Path()
                    for index in values.indices {
                        let point = CGPoint(
                            x: inset + CGFloat(index) / 4 * width,
                            y: inset + (1 - CGFloat(values[index])) * height
                        )
                        if index == 0 { curve.move(to: point) }
                        else { curve.addLine(to: point) }
                    }
                    context.stroke(curve, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
                .accessibilityHidden(true)

                ForEach(values.indices, id: \.self) { index in
                    Circle()
                        .fill(curvePoint == index ? tint : Color(white: 0.12))
                        .overlay { Circle().strokeBorder(tint, lineWidth: 1.5) }
                        .frame(width: 12, height: 12)
                        .position(x: inset + CGFloat(index) / 4 * width, y: inset + (1 - CGFloat(values[index])) * height)
                        .accessibilityLabel("\(curveNames[curveChannel])控制点 \(index + 1)")
                        .accessibilityValue(String(format: "%.0f%%", values[index] * 100))
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment:
                                recipe.post.curves[curveChannel][index] = min(1, values[index] + 0.02)
                            case .decrement:
                                recipe.post.curves[curveChannel][index] = max(0, values[index] - 0.02)
                            @unknown default:
                                break
                            }
                        }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let fraction = (gesture.startLocation.x - inset) / width
                        let index = curvePoint ?? min(4, max(0, Int((fraction * 4).rounded())))
                        curvePoint = index
                        let output = Float(1 - (gesture.location.y - inset) / height)
                        recipe.post.curves[curveChannel][index] = min(1, max(0, output))
                    }
                    .onEnded { _ in curvePoint = nil }
            )
        }
    }

    private var mixerControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(mixerNames.indices, id: \.self) { index in
                    let tint = Color(hue: mixerHues[index], saturation: 0.75, brightness: 0.98)
                    Button {
                        mixerChannel = index
                    } label: {
                        Circle()
                            .fill(tint)
                            .frame(width: 16, height: 16)
                            .padding(4)
                            .overlay {
                                Circle().strokeBorder(mixerChannel == index ? Color.white : .clear, lineWidth: 1.5)
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mixerNames[index])
                    .accessibilityAddTraits(mixerChannel == index ? .isSelected : [])
                }
            }
            slider("色相", matrixValue(\.mixer, row: mixerChannel, column: 0))
            slider("饱和度", matrixValue(\.mixer, row: mixerChannel, column: 1))
            slider("明度", matrixValue(\.mixer, row: mixerChannel, column: 2))
        }
    }

    private var gradingControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(gradingNames.indices, id: \.self) { index in
                    option(gradingNames[index], active: gradingRange == index) { gradingRange = index }
                }
            }
            HStack(alignment: .center, spacing: 16) {
                GradingColorWheel(values: $recipe.post.grading[gradingRange])
                    .frame(width: 112, height: 112)
                VStack(spacing: 4) {
                    slider("色相", matrixValue(\.grading, row: gradingRange, column: 0), range: 0...1, factor: 360, format: "%.0f°", compact: true)
                    slider("饱和度", matrixValue(\.grading, row: gradingRange, column: 1), range: 0...1, compact: true)
                    slider("明度", matrixValue(\.grading, row: gradingRange, column: 2), compact: true)
                }
            }
        }
    }

    private var maskControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                option("关闭", active: recipe.post.maskMode == 0) { recipe.post.maskMode = 0 }
                option("径向", active: recipe.post.maskMode == 1) { recipe.post.maskMode = 1 }
                option("线性", active: recipe.post.maskMode == 2) { recipe.post.maskMode = 2 }
            }
            if recipe.post.maskMode != 0 {
                slider("曝光", $recipe.post.maskExposure, range: -3...3, step: 0.01, format: "%+.2f EV")
                slider("饱和度", $recipe.post.maskSaturation)
                slider(recipe.post.maskMode == 1 ? "半径" : "宽度", $recipe.post.maskRadius, range: 0.01...1, reset: PostAdjustments().maskRadius)
                slider("羽化", $recipe.post.maskFeather, range: 0...1, reset: PostAdjustments().maskFeather)
                if recipe.post.maskMode == 2 {
                    slider("角度", $recipe.post.maskAngle, range: -180...180, step: 1, format: "%+.0f°")
                }
                slider("中心 X", $recipe.post.maskX, range: 0...1, reset: 0.5)
                slider("中心 Y", $recipe.post.maskY, range: 0...1, reset: 0.5)
                Toggle("反转蒙版", isOn: $recipe.post.maskInvert)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .tint(brass)
            }
        }
    }

    private func option(_ title: String, active: Bool, swatch: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? brass : .white.opacity(0.72))
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? brass.opacity(0.14) : .white.opacity(0.06))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(active ? brass.opacity(0.42) : .clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func slider(
        _ title: String,
        _ value: Binding<Float>,
        range: ClosedRange<Float> = -1...1,
        step: Float = 0.01,
        reset: Float = 0,
        factor: Float? = nil,
        format: String? = nil,
        compact: Bool = false
    ) -> some View {
        let displayed = value.wrappedValue * (factor ?? (format == nil ? 100 : 1))
        let displayFormat = format ?? (range.lowerBound < 0 ? "%+.0f" : "%.0f%%")

        return HStack(spacing: compact ? 5 : 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.83))
                .frame(width: compact ? 39 : 61, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: value, in: range, step: step) {
                Text(title)
            }
            .tint(brass)
            Button {
                value.wrappedValue = reset
            } label: {
                Text(String(format: displayFormat, displayed))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(abs(value.wrappedValue - reset) < step / 2 ? .white.opacity(0.52) : brass)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: compact ? 34 : 55, height: 30, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重置\(title)")
        }
    }

    private func matrixValue(_ keyPath: WritableKeyPath<PostAdjustments, [[Float]]>, row: Int, column: Int) -> Binding<Float> {
        Binding {
            recipe.post[keyPath: keyPath][row][column]
        } set: { value in
            recipe.post[keyPath: keyPath][row][column] = value
        }
    }
}

private struct GradingColorWheel: View {
    @Binding var values: [Float]

    var body: some View {
        GeometryReader { proxy in
            let center = proxy.size.width / 2
            let radius = max(1, center - 6)
            let angle = Double(values[0]) * 2 * .pi
            let distance = CGFloat(values[1]) * radius
            let colors = (0...12).map {
                Color(hue: Double($0 % 12) / 12, saturation: 0.92, brightness: 0.94)
            }

            ZStack {
                Circle()
                    .fill(AngularGradient(colors: colors, center: .center))
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.72), .clear], center: .center, startRadius: 0, endRadius: radius))
                Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1)
                Circle()
                    .fill(Color.black.opacity(0.34))
                    .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                    .frame(width: 12, height: 12)
                    .position(
                        x: center + CGFloat(cos(angle)) * distance,
                        y: center + CGFloat(sin(angle)) * distance
                    )
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let x = gesture.location.x - center
                        let y = gesture.location.y - center
                        let angle = atan2(y, x) / (2 * .pi)
                        let distance = hypot(x, y)
                        var updated = values
                        if distance > 1 {
                            updated[0] = Float(angle < 0 ? angle + 1 : angle)
                        }
                        updated[1] = min(1, Float(distance / radius))
                        values = updated
                    }
            )
            .accessibilityHidden(true)
        }
    }
}
