import SwiftUI

/// Etching and edge falloff confined to the displayed image.
struct FinderGlass: View {
    let bodyStyle: CameraBodyStyle
    let showGrid: Bool

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let shortSide = min(size.width, size.height)
            guard shortSide > 0 else { return }

            switch bodyStyle {
            case .hasselblad:
                drawGlass(in: context, bounds: bounds, falloff: 0.23,
                          reflection: Color(red: 0.98, green: 0.86, blue: 0.68))
                if showGrid {
                    drawGrid(in: context, bounds: bounds, divisions: 4, opacity: 0.22)
                }
                drawFocusAid(in: context, bounds: bounds, radius: shortSide * 0.062,
                             splitAngle: 0, stipple: true)
            case .rb67:
                drawGlass(in: context, bounds: bounds, falloff: 0.28,
                          reflection: Color(red: 0.79, green: 0.88, blue: 0.82))
                if showGrid {
                    drawGrid(in: context, bounds: bounds, divisions: 3, opacity: 0.23)
                }
                drawSideMarks(in: context, bounds: bounds)
                drawFocusAid(in: context, bounds: bounds, radius: shortSide * 0.074,
                             splitAngle: -.pi / 4, stipple: false)
            case .f3:
                drawGlass(in: context, bounds: bounds, falloff: 0.14,
                          reflection: Color(red: 0.72, green: 0.82, blue: 0.98))
                if showGrid {
                    drawGrid(in: context, bounds: bounds, divisions: 3, opacity: 0.19)
                }
                drawFocusAid(in: context, bounds: bounds, radius: shortSide * 0.049,
                             splitAngle: 0, stipple: true)
            case .custom:
                if showGrid {
                    drawGrid(in: context, bounds: bounds, divisions: 3, opacity: 0.20)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawGlass(in context: GraphicsContext, bounds: CGRect, falloff: Double,
                           reflection: Color) {
        let surface = Path(bounds)
        // Edge gradients follow the image rectangle at every aspect ratio.
        let horizontal = Gradient(stops: [
            .init(color: .black.opacity(falloff), location: 0),
            .init(color: .clear, location: 0.16),
            .init(color: .clear, location: 0.84),
            .init(color: .black.opacity(falloff), location: 1)
        ])
        let vertical = Gradient(stops: [
            .init(color: .black.opacity(falloff * 0.68), location: 0),
            .init(color: .clear, location: 0.20),
            .init(color: .clear, location: 0.80),
            .init(color: .black.opacity(falloff * 0.82), location: 1)
        ])
        context.fill(surface, with: .linearGradient(horizontal,
            startPoint: .zero, endPoint: CGPoint(x: bounds.width, y: 0)))
        context.fill(surface, with: .linearGradient(vertical,
            startPoint: .zero, endPoint: CGPoint(x: 0, y: bounds.height)))
        context.fill(surface, with: .radialGradient(
            Gradient(colors: [reflection.opacity(0.10), .clear]),
            center: CGPoint(x: bounds.width * 0.15, y: 0),
            startRadius: 0, endRadius: min(bounds.width, bounds.height) * 0.58))
    }

    private func drawFocusAid(in context: GraphicsContext, bounds: CGRect, radius: CGFloat,
                              splitAngle: CGFloat, stipple: Bool) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let inner = radius * 0.58
        var etching = Path()
        for ring in [inner, radius] {
            etching.addEllipse(in: CGRect(x: center.x - ring, y: center.y - ring,
                                         width: ring * 2, height: ring * 2))
        }
        let splitX = cos(splitAngle) * inner
        let splitY = sin(splitAngle) * inner
        etching.move(to: CGPoint(x: center.x - splitX, y: center.y - splitY))
        etching.addLine(to: CGPoint(x: center.x + splitX, y: center.y + splitY))
        stroke(etching, in: context, opacity: 0.63, width: 0.65)

        if stipple {
            var texture = Path()
            let dotRadius: CGFloat = 0.45
            for index in 0..<32 {
                let angle = CGFloat(index) * (.pi / 16)
                let distance = radius * (index.isMultiple(of: 2) ? 0.79 : 0.88)
                let x = center.x + cos(angle) * distance
                let y = center.y + sin(angle) * distance
                texture.addEllipse(in: CGRect(x: x - dotRadius, y: y - dotRadius,
                                              width: dotRadius * 2, height: dotRadius * 2))
            }
            context.fill(texture, with: .color(.white.opacity(0.32)))
        }
    }

    private func drawGrid(in context: GraphicsContext, bounds: CGRect, divisions: Int,
                          opacity: Double) {
        let inset: CGFloat = 4
        let openingRadius = min(bounds.width, bounds.height) * 0.099
        var grid = Path()
        for index in 1..<divisions {
            let fraction = CGFloat(index) / CGFloat(divisions)
            let x = bounds.width * fraction
            let y = bounds.height * fraction
            if index * 2 == divisions {
                grid.move(to: CGPoint(x: x, y: inset))
                grid.addLine(to: CGPoint(x: x, y: bounds.midY - openingRadius))
                grid.move(to: CGPoint(x: x, y: bounds.midY + openingRadius))
                grid.addLine(to: CGPoint(x: x, y: bounds.maxY - inset))
                grid.move(to: CGPoint(x: inset, y: y))
                grid.addLine(to: CGPoint(x: bounds.midX - openingRadius, y: y))
                grid.move(to: CGPoint(x: bounds.midX + openingRadius, y: y))
                grid.addLine(to: CGPoint(x: bounds.maxX - inset, y: y))
            } else {
                grid.move(to: CGPoint(x: x, y: inset))
                grid.addLine(to: CGPoint(x: x, y: bounds.maxY - inset))
                grid.move(to: CGPoint(x: inset, y: y))
                grid.addLine(to: CGPoint(x: bounds.maxX - inset, y: y))
            }
        }
        stroke(grid, in: context, opacity: opacity, width: 0.5)
    }

    private func drawSideMarks(in context: GraphicsContext, bounds: CGRect) {
        var marks = Path()
        let length = min(bounds.width, bounds.height) * 0.037
        let sides: [CGFloat] = [-1, 1]
        for side in sides {
            let x = bounds.midX + side * bounds.width * 0.41
            marks.move(to: CGPoint(x: x, y: bounds.midY - length))
            marks.addLine(to: CGPoint(x: x, y: bounds.midY + length))
            marks.move(to: CGPoint(x: x, y: bounds.midY))
            marks.addLine(to: CGPoint(x: x - side * length * 0.58, y: bounds.midY))
        }
        stroke(marks, in: context, opacity: 0.39, width: 0.65)
    }

    private func stroke(_ path: Path, in context: GraphicsContext, opacity: Double,
                        width: CGFloat) {
        context.stroke(path, with: .color(.black.opacity(opacity * 0.65)), lineWidth: width + 0.8)
        context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: width)
    }
}
