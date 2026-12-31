import UIKit

enum QuartzDate {
    // Lit segments from top, upper right, lower right, bottom, lower left, upper left, and center.
    private static let segmentsByDigit: [UInt8] = [
        0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F
    ]

    private static let segments: [(x: CGFloat, y: CGFloat, length: CGFloat, vertical: Bool)] = [
        (3, 0, 25, false), (25, 2.2, 19.7, true), (25, 23, 20, true),
        (3, 40.5, 25, false), (0, 23, 20, true), (0, 2.2, 19.7, true),
        (3, 20.3, 25, false)
    ]

    static func draw(_ date: Date, in context: CGContext, imageSize: CGSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day else { return }

        // Size follows the short edge and the lower-right inset follows the image proportions.
        let scale = min(imageSize.width, imageSize.height) / 1334
        let origin = CGPoint(x: imageSize.width * 0.8965 - 346 * scale,
                             y: imageSize.height * (1220.0 / 1334) - 46 * scale)
        let path = CGMutablePath()
        addSegment(to: path, x: 0, y: 0, length: 18, vertical: true)
        addSegment(to: path, x: 20, y: 0, length: 18, vertical: true)

        var x: CGFloat = 44
        for value in [year % 100, month, day] {
            addDigit(value / 10, to: path, x: x)
            addDigit(value % 10, to: path, x: x + 45)
            x += 112
        }

        var transform = CGAffineTransform(a: scale, b: 0, c: -0.115 * scale, d: scale,
                                          tx: origin.x + 2 * scale, ty: origin.y)
        guard let imprint = path.copy(using: &transform) else { return }

        context.saveGState()
        defer { context.restoreGState() }

        // Model a narrow slit projected through a slightly defocused date back.
        // Offset exposures soften the horizontal edges more than the vertical ones.
        context.setBlendMode(.screen)
        for (spread, opacity, green) in [(5.2, 0.14, 0.15), (2.6, 0.32, 0.30), (1.15, 0.80, 0.49)] {
            let radius = CGFloat(spread) * scale
            for offset in -3...3 {
                context.saveGState()
                let weight = CGFloat(4 - abs(offset)) / 16
                context.translateBy(x: radius * CGFloat(offset) * 0.75, y: 0)
                context.setFillColor(UIColor(red: 1, green: CGFloat(green), blue: 0.012,
                                             alpha: CGFloat(opacity) * weight).cgColor)
                context.addPath(imprint)
                context.fillPath()
                context.restoreGState()
            }
        }
        context.setShadow(offset: .zero, blur: 3.8 * scale,
                          color: UIColor(red: 1, green: 0.18, blue: 0, alpha: 0.75).cgColor)
        context.setFillColor(UIColor(red: 1, green: 0.48, blue: 0.02, alpha: 0.32).cgColor)
        context.addPath(imprint)
        context.fillPath()
    }

    private static func addDigit(_ digit: Int, to path: CGMutablePath, x: CGFloat) {
        let mask = segmentsByDigit[digit]
        for (index, segment) in segments.enumerated() where mask & (1 << index) != 0 {
            addSegment(to: path, x: x + segment.x, y: segment.y,
                       length: segment.length, vertical: segment.vertical)
        }
    }

    private static func addSegment(to path: CGMutablePath, x: CGFloat, y: CGFloat,
                                   length: CGFloat, vertical: Bool) {
        let thickness: CGFloat = vertical ? 6.6 : 5.4
        let cut: CGFloat = 2.6
        let corners: [(CGFloat, CGFloat)] = [
            (0, 0), (length - cut, 0), (length, thickness / 2),
            (length - cut, thickness), (cut * 1.7, thickness)
        ]
        let points = corners.map { along, across in
            vertical ? CGPoint(x: x + across, y: y + along) : CGPoint(x: x + along, y: y + across)
        }
        path.addLines(between: points)
        path.closeSubpath()
    }
}
