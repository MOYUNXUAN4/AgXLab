import CoreGraphics
import Foundation
import UIKit

/// Renders authentic analog 35mm contact sheets, vintage single-frame sprocket film borders, and retro quartz date imprints.
enum ContactSheetRenderer {
    /// Applies physical finishing effects in order: quartz LED date stamp inside image, then vintage darkroom film rebate outside.
    static func applyFinishing(to image: UIImage, recipe: DevelopRecipe, frameCode: String, capturedAt: Date) -> UIImage {
        var result = image
        if recipe.showDateImprint {
            result = applyDateImprint(to: result, date: capturedAt)
        }
        if recipe.showFilmBorder {
            let stock = FilmPack.shared.film(id: recipe.filmId)
            result = applyFilmBorder(to: result, stock: stock, gauge: recipe.filmGauge, frameCode: frameCode)
        }
        return result
    }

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
            ctx.cgContext.saveGState()
            attrStr.draw(in: rect)
            attrStr.draw(in: rect)
            ctx.cgContext.restoreGState()
        }
    }

    /// Wraps a single developed frame in an authentic black film rebate with 35mm sprocket holes (or 120/4x5 medium-format edge markings).
    static func applyFilmBorder(to image: UIImage, stock: FilmStock, gauge: FilmGauge, frameCode: String) -> UIImage {
        let imgW = image.size.width
        let imgH = image.size.height
        guard imgW > 0, imgH > 0 else { return image }

        let shortEdge = min(imgW, imgH)
        let isPortrait = imgH > imgW
        let hasSprockets = gauge.hasSprockets

        // For 35mm/half-frame, sprocket strips run along the long film edges (left/right for vertical shots, top/bottom for horizontal shots)
        let bandThick = round(shortEdge * (hasSprockets ? 0.125 : 0.075))
        let sideMargin = round(shortEdge * 0.032)

        let totalW: CGFloat
        let totalH: CGFloat
        let photoRect: CGRect

        if isPortrait {
            totalW = imgW + bandThick * 2
            totalH = imgH + sideMargin * 2
            photoRect = CGRect(x: bandThick, y: sideMargin, width: imgW, height: imgH)
        } else {
            totalW = imgW + sideMargin * 2
            totalH = imgH + bandThick * 2
            photoRect = CGRect(x: sideMargin, y: bandThick, width: imgW, height: imgH)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0

        return UIGraphicsImageRenderer(size: CGSize(width: totalW, height: totalH), format: format).image { ctx in
            let cg = ctx.cgContext

            // Rich darkroom celluloid black base
            UIColor(red: 0.055, green: 0.052, blue: 0.048, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))

            // Subtle dark gate rebate shadow right around the exposed frame
            UIColor.black.setFill()
            cg.fill(photoRect.insetBy(dx: -3, dy: -3))
            image.draw(in: photoRect)

            let amberColor = stock.isBW
                ? UIColor(white: 0.85, alpha: 0.86)
                : UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 0.90)

            let edgeFontSize = max(11, bandThick * (hasSprockets ? 0.19 : 0.30))
            let edgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: edgeFontSize, weight: .bold),
                .foregroundColor: amberColor,
                .kern: edgeFontSize * 0.12
            ]

            let topLabel = "▷ \(frameCode)   \(stock.shortCode)   ISO \(stock.iso)"
            let bottomLabel = "AGXLAB  \(gauge.shortLabel)  SAFETY FILM   \(frameCode)"

            if isPortrait {
                // Sprocket holes along left and right edges (rotated vertical 35mm strip)
                if hasSprockets {
                    let holeW = bandThick * 0.44
                    let holeH = holeW * 0.72
                    let step = holeH * 2.05
                    let xLeft = bandThick * 0.22
                    let xRight = totalW - bandThick * 0.22 - holeW
                    UIColor(red: 0.93, green: 0.92, blue: 0.89, alpha: 0.94).setFill()
                    var y = sideMargin * 0.7
                    while y + holeH < totalH - sideMargin * 0.5 {
                        UIBezierPath(roundedRect: CGRect(x: xLeft, y: y, width: holeW, height: holeH), cornerRadius: holeH * 0.22).fill()
                        UIBezierPath(roundedRect: CGRect(x: xRight, y: y, width: holeW, height: holeH), cornerRadius: holeH * 0.22).fill()
                        y += step
                    }
                }

                // Vertical rotated edge markings inside left & right rebates
                cg.saveGState()
                cg.translateBy(x: bandThick * (hasSprockets ? 0.84 : 0.62), y: totalH - sideMargin * 1.6)
                cg.rotate(by: -.pi / 2)
                NSAttributedString(string: topLabel, attributes: edgeAttrs).draw(at: .zero)
                cg.restoreGState()

                cg.saveGState()
                cg.translateBy(x: totalW - bandThick * (hasSprockets ? 0.84 : 0.62), y: sideMargin * 1.6)
                cg.rotate(by: .pi / 2)
                NSAttributedString(string: bottomLabel, attributes: edgeAttrs).draw(at: .zero)
                cg.restoreGState()
            } else {
                // Horizontal 35mm / 120 strip: sprocket holes along top and bottom bands
                if hasSprockets {
                    let holeH = bandThick * 0.42
                    let holeW = holeH * 1.35
                    let step = holeW * 1.85
                    let yTop = bandThick * 0.18
                    let yBot = totalH - bandThick * 0.18 - holeH
                    UIColor(red: 0.93, green: 0.92, blue: 0.89, alpha: 0.94).setFill()
                    var x = sideMargin * 0.7
                    while x + holeW < totalW - sideMargin * 0.5 {
                        UIBezierPath(roundedRect: CGRect(x: x, y: yTop, width: holeW, height: holeH), cornerRadius: holeH * 0.22).fill()
                        UIBezierPath(roundedRect: CGRect(x: x, y: yBot, width: holeW, height: holeH), cornerRadius: holeH * 0.22).fill()
                        x += step
                    }
                }

                let topTextY = hasSprockets ? bandThick * 0.68 : (bandThick - edgeFontSize) * 0.45
                let botTextY = totalH - bandThick + (hasSprockets ? bandThick * 0.12 : (bandThick - edgeFontSize) * 0.45)
                NSAttributedString(string: topLabel, attributes: edgeAttrs).draw(at: CGPoint(x: sideMargin + 8, y: topTextY))
                NSAttributedString(string: bottomLabel, attributes: edgeAttrs).draw(at: CGPoint(x: sideMargin + 8, y: botTextY))
            }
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

            UIColor(red: 0.045, green: 0.045, blue: 0.05, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))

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

                UIColor(red: 0.085, green: 0.075, blue: 0.068, alpha: 1.0).setFill()
                UIBezierPath(roundedRect: stripRect, cornerRadius: 8).fill()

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

                for col in 0..<cols {
                    let idx = row * cols + col
                    guard idx < items.count else { break }
                    let entry = items[idx]
                    let cellX = outerMargin + frameSpacing + CGFloat(col) * (cellWidth + frameSpacing)
                    let cellY = stripY + sprocketBand
                    let cellRect = CGRect(x: cellX, y: cellY, width: cellWidth, height: cellHeight)

                    let stockCode = FilmPack.shared.film(id: entry.frame.recipe.filmId).shortCode
                    NSAttributedString(string: "▷ \(entry.frame.frameCode)  \(stockCode)", attributes: edgeAttrs)
                        .draw(at: CGPoint(x: cellX + 4, y: stripY + 32))
                    NSAttributedString(string: "\(entry.frame.frameCode)", attributes: edgeAttrs)
                        .draw(at: CGPoint(x: cellX + cellWidth * 0.44, y: stripY + stripHeight - 50))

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
