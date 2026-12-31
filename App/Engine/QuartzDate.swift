import UIKit

enum QuartzDate {
    // Lit segments from top, upper right, lower right, bottom, lower left, upper left, and center.
    private static let segmentsByDigit: [UInt8] = [
        0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F
    ]

    private static let segments: [(x: CGFloat, y: CGFloat, length: CGFloat, vertical: Bool)] = [
        (4, 0, 27, false), (30, 3.8, 18.2, true), (30, 24, 18.2, true),
        (4, 39.8, 27, false), (0, 24, 18.2, true), (0, 3.8, 18.2, true),
        (4, 19.9, 27, false)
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
        addSegment(to: path, x: 0, y: 0, length: 12, vertical: true)
        addSegment(to: path, x: 13, y: 0, length: 12, vertical: true)

        var x: CGFloat = 39
        for value in [year % 100, month, day] {
            addDigit(value / 10, to: path, x: x)
            addDigit(value % 10, to: path, x: x + 46)
            x += 113
        }

        var transform = CGAffineTransform(a: scale, b: 0, c: -0.17 * scale, d: scale,
                                          tx: origin.x + 2 * scale, ty: origin.y)
        guard let imprint = path.copy(using: &transform) else { return }

        context.saveGState()
        defer { context.restoreGState() }

        context.setShadow(offset: .zero, blur: 4.6 * scale,
                          color: UIColor(red: 1, green: 0.27, blue: 0.025, alpha: 0.88).cgColor)
        context.setStrokeColor(UIColor(red: 1, green: 0.32, blue: 0.04, alpha: 0.38).cgColor)
        context.setLineWidth(1.7 * scale)
        context.setLineJoin(.round)
        context.addPath(imprint)
        context.strokePath()

        context.setShadow(offset: .zero, blur: 1.7 * scale,
                          color: UIColor(red: 1, green: 0.52, blue: 0.09, alpha: 0.72).cgColor)
        context.setFillColor(UIColor(red: 1, green: 0.59, blue: 0.14, alpha: 0.88).cgColor)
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
        let thickness: CGFloat = 6.2
        let cut: CGFloat = 2
        let corners: [(CGFloat, CGFloat)] = [
            (cut, 0), (length - cut, 0), (length, cut), (length, thickness - cut),
            (length - cut, thickness), (cut, thickness), (0, thickness - cut), (0, cut)
        ]
        let points = corners.map { along, across in
            vertical ? CGPoint(x: x + across, y: y + along) : CGPoint(x: x + along, y: y + across)
        }
        path.addLines(between: points)
        path.closeSubpath()
    }
}
