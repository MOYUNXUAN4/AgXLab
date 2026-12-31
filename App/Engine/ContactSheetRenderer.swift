import CoreGraphics
import Foundation
import UIKit

/// Renders authentic analog 35mm contact sheets and retro quartz data-back date imprints.
enum ContactSheetRenderer {
    /// Burns a classic glowing amber-orange LED quartz date stamp (`'26 12 31`) into the bottom-right corner.
    static func applyDateImprint(to image: UIImage, date: Date) -> UIImage {
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            image.draw(in: CGRect(origin: .zero, size: size))

            let cal = Calendar.current
            let y = cal.component(.year, from: date) % 100
            let m = cal.component(.month, from: date)
            let d = cal.component(.day, from: date)
            let stamp = String(format: "'%02d  %02d  %02d", y, m, d)

            let fontSize = max(14, min(size.width, size.height) * 0.036)
            let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)

            let glow = NSShadow()
            glow.shadowColor = UIColor(red: 1.0, green: 0.25, blue: 0.04, alpha: 0.90)
            glow.shadowBlurRadius = fontSize * 0.42
            glow.shadowOffset = .zero

            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor(red: 1.0, green: 0.62, blue: 0.18, alpha: 0.94),
                .shadow: glow,
                .kern: fontSize * 0.08
            ]
            let attrStr = NSAttributedString(string: stamp, attributes: attrs)
            let textSize = attrStr.size()
            let marginX = size.width * 0.045
            let marginY = size.height * 0.04
            let rect = CGRect(
                x: size.width - textSize.width - marginX,
                y: size.height - textSize.height - marginY,
                width: textSize.width,
                height: textSize.height
            )
            // Draw twice for authentic red-orange halation bloom around LED digits
            ctx.cgContext.saveGState()
            attrStr.draw(in: rect)
            attrStr.draw(in: rect)
            ctx.cgContext.restoreGState()
        }
    }

    /// Renders a darkroom 35mm contact sheet (rows of 4 frames with sprocket holes, stock edge codes & frame numbers).
    static func renderContactSheet(
        items: [(frame: DarkroomFrame, image: UIImage)],
        rollTitle: String = "ROLL 01"
    ) -> UIImage {
        let count = max(1, items.count)
        let cols = min(4, count)
        let rows = Int(ceil(Double(count) / Double(cols)))

        let sheetWidth: CGFloat = 2400
        let outerMargin: CGFloat = 88
        let headerHeight: CGFloat = 170
        let footerHeight: CGFloat = 84
        let stripGap: CGFloat = 52
        let sprocketBand: CGFloat = 54
        let frameSpacing: CGFloat = 22

        let stripWidth = sheetWidth - outerMargin * 2
        let cellWidth = (stripWidth - frameSpacing * CGFloat(cols + 1)) / CGFloat(cols)
        let cellHeight = cellWidth * (2.0 / 3.0)
        let stripHeight = cellHeight + sprocketBand * 2

        let sheetHeight = headerHeight + CGFloat(rows) * stripHeight + CGFloat(max(0, rows - 1)) * stripGap + footerHeight

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0

        return UIGraphicsImageRenderer(size: CGSize(width: sheetWidth, height: sheetHeight), format: format).image { ctx in
            let cg = ctx.cgContext

            // Deep darkroom paper black background
            UIColor(red: 0.045, green: 0.045, blue: 0.05, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))

            // Header bar
            let df = DateFormatter()
            df.dateFormat = "yyyy.MM.dd"
            let dateText = df.string(from: items.first?.frame.capturedAt ?? Date())
            let primaryStock = items.first.map { FilmPack.shared.film(id: $0.frame.recipe.filmId).shortCode } ?? "AGXLAB"

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 38, weight: .bold),
                .foregroundColor: UIColor(white: 0.92, alpha: 1.0),
                .kern: 3.0
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor(red: 0.92, green: 0.68, blue: 0.28, alpha: 0.92),
                .kern: 2.0
            ]
            NSAttributedString(string: "AgXLab  ·  \(rollTitle)", attributes: titleAttrs)
                .draw(at: CGPoint(x: outerMargin, y: 48))
            NSAttributedString(string: "\(primaryStock)   |   \(items.count) FRAMES   |   \(dateText)", attributes: subAttrs)
                .draw(at: CGPoint(x: outerMargin, y: 102))

            // Subtle hairline rule
            UIColor(white: 0.22, alpha: 1.0).setFill()
            cg.fill(CGRect(x: outerMargin, y: headerHeight - 24, width: stripWidth, height: 2))

            let edgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 16, weight: .bold),
                .foregroundColor: UIColor(red: 0.95, green: 0.66, blue: 0.22, alpha: 0.88),
                .kern: 1.5
            ]

            for row in 0..<rows {
                let stripY = headerHeight + CGFloat(row) * (stripHeight + stripGap)
                let stripRect = CGRect(x: outerMargin, y: stripY, width: stripWidth, height: stripHeight)

                // Film strip cellulose base
                UIColor(red: 0.085, green: 0.075, blue: 0.068, alpha: 1.0).setFill()
                UIBezierPath(roundedRect: stripRect, cornerRadius: 8).fill()

                // 35mm sprocket holes along top and bottom bands
                let holeW: CGFloat = 24
                let holeH: CGFloat = 18
                let holeStep: CGFloat = 56
                UIColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1.0).setFill()
                var hx = outerMargin + 22
                while hx + holeW < outerMargin + stripWidth - 16 {
                    UIBezierPath(roundedRect: CGRect(x: hx, y: stripY + 11, width: holeW, height: holeH), cornerRadius: 4).fill()
                    UIBezierPath(roundedRect: CGRect(x: hx, y: stripY + stripHeight - 11 - holeH, width: holeW, height: holeH), cornerRadius: 4).fill()
                    hx += holeStep
                }

                // Draw frames in this strip
                for col in 0..<cols {
                    let idx = row * cols + col
                    guard idx < items.count else { break }
                    let entry = items[idx]
                    let cellX = outerMargin + frameSpacing + CGFloat(col) * (cellWidth + frameSpacing)
                    let cellY = stripY + sprocketBand
                    let cellRect = CGRect(x: cellX, y: cellY, width: cellWidth, height: cellHeight)

                    // Edge markings above & below each frame
                    let stockCode = FilmPack.shared.film(id: entry.frame.recipe.filmId).shortCode
                    NSAttributedString(string: "▷ \(entry.frame.frameCode)  \(stockCode)", attributes: edgeAttrs)
                        .draw(at: CGPoint(x: cellX + 4, y: stripY + 32))
                    NSAttributedString(string: "\(entry.frame.frameCode)", attributes: edgeAttrs)
                        .draw(at: CGPoint(x: cellX + cellWidth * 0.44, y: stripY + stripHeight - 50))

                    // Aspect-fit image inside 35mm gate with crisp black rebate
                    UIColor.black.setFill()
                    cg.fill(cellRect)

                    let imgSize = entry.image.size
                    if imgSize.width > 0 && imgSize.height > 0 {
                        let scale = min(cellRect.width / imgSize.width, cellRect.height / imgSize.height)
                        let drawW = imgSize.width * scale
                        let drawH = imgSize.height * scale
                        let drawRect = CGRect(
                            x: cellRect.midX - drawW * 0.5,
                            y: cellRect.midY - drawH * 0.5,
                            width: drawW,
                            height: drawH
                        )
                        entry.image.draw(in: drawRect)
                    }
                }
            }

            // Footer watermark
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .regular),
                .foregroundColor: UIColor(white: 0.45, alpha: 1.0),
                .kern: 1.6
            ]
            NSAttributedString(
                string: "SPECTRAL PHYSICAL EMULSION ENGINE · OPEN SOURCE GPL-3.0 / CC BY-SA 4.0",
                attributes: footerAttrs
            ).draw(at: CGPoint(x: outerMargin, y: sheetHeight - 48))
        }
    }
}
