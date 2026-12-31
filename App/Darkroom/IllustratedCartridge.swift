import SwiftUI

/// A lit 35mm cassette built from its shell, printed wrap and recessed spool.
struct IllustratedCartridge: View {
    let stock: FilmStock
    var width: CGFloat = 54

    private var artwork: FilmCartridgeArtwork { .init(stock: stock) }

    var body: some View {
        let unit = width / 54
        let metal = LinearGradient(stops: [
            .init(color: Color(white: 0.18), location: 0),
            .init(color: Color(white: 0.72), location: 0.16),
            .init(color: Color(white: 0.34), location: 0.45),
            .init(color: Color(white: 0.54), location: 0.71),
            .init(color: Color(white: 0.12), location: 1)
        ], startPoint: .leading, endPoint: .trailing)

        ZStack(alignment: .top) {
            Capsule().fill(.black.opacity(0.9))
                .frame(width: width * 1.12, height: 8 * unit)
                .blur(radius: 4 * unit)
                .offset(y: 71 * unit)

            RoundedRectangle(cornerRadius: 2 * unit)
                .fill(metal)
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.black.opacity(0.76))
                        .frame(width: 9 * unit, height: 2 * unit)
                        .padding(.top, unit)
                }
                .frame(width: 14 * unit, height: 10 * unit)
                .offset(x: -3 * unit)

            RoundedRectangle(cornerRadius: 3 * unit)
                .fill(.black)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(metal)
                        .frame(width: 2 * unit)
                        .padding(.vertical, 3 * unit)
                }
                .frame(width: 8 * unit, height: 55 * unit)
                .offset(x: 25 * unit, y: 13 * unit)

            VStack(spacing: 0) {
                rim(metal, height: 6 * unit)
                printedWrap(unit: unit)
                    .frame(height: 55 * unit)
                rim(metal, height: 5 * unit)
            }
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: 5 * unit))
            .overlay {
                RoundedRectangle(cornerRadius: 5 * unit)
                    .strokeBorder(.black.opacity(0.54), lineWidth: max(0.5, unit))
            }
            .offset(y: 7 * unit)
        }
        .frame(width: width + 9 * unit, height: 77 * unit)
        .accessibilityHidden(true)
    }

    private func rim(_ metal: LinearGradient, height: CGFloat) -> some View {
        Rectangle()
            .fill(metal)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.24)).frame(height: 0.6) }
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.72)).frame(height: 1) }
            .frame(height: height)
    }

    private func printedWrap(unit: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            artwork.base
            VStack(spacing: 0) {
                artwork.band.frame(height: 12 * unit)
                artwork.stripe.frame(height: 2 * unit)
                Spacer(minLength: 0)
                artwork.stripe.frame(height: 3 * unit)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(artwork.maker)
                    .font(.system(size: 5.2 * unit, weight: .black, design: .monospaced))
                    .foregroundStyle(artwork.bandInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(height: 12 * unit, alignment: .center)
                Spacer(minLength: 0)
                Text(artwork.title)
                    .font(.system(size: 8.8 * unit, weight: .black, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 2 * unit) {
                    Text("\(stock.iso)")
                        .font(.system(size: 7.8 * unit, weight: .black, design: .monospaced))
                    Spacer(minLength: 0)
                    Text("135")
                        .font(.system(size: 4.6 * unit, weight: .bold, design: .monospaced))
                        .opacity(0.76)
                }
                .padding(.bottom, 5 * unit)
            }
            .foregroundStyle(artwork.ink)
            .padding(.leading, 6 * unit)
            .padding(.trailing, 7 * unit)

            Rectangle().fill(LinearGradient(stops: [
                .init(color: .black.opacity(0.55), location: 0),
                .init(color: .clear, location: 0.17),
                .init(color: .white.opacity(0.24), location: 0.32),
                .init(color: .clear, location: 0.51),
                .init(color: .black.opacity(0.18), location: 0.75),
                .init(color: .black.opacity(0.62), location: 1)
            ], startPoint: .leading, endPoint: .trailing))
        }
    }
}

private struct FilmCartridgeArtwork {
    let stock: FilmStock

    private var family: String { stock.id.split(separator: "_").first.map(String.init) ?? "" }

    var maker: String {
        switch family {
        case "kodak": "KODAK"
        case "fujifilm": "FUJIFILM"
        case "cinestill": "CINESTILL"
        case "ilford": "ILFORD"
        case "harman": "HARMAN"
        case "agfa": "AGFA"
        case "konica": "KONICA"
        case "lomography": "LOMOGRAPHY"
        default: "FOTUFILM"
        }
    }

    var title: String {
        let code = stock.shortCode
        let isoSuffix = " \(stock.iso)"
        return code.hasSuffix(isoSuffix) ? String(code.dropLast(isoSuffix.count)) : code
    }

    var base: Color {
        switch (family, stock.stockCategory) {
        case ("kodak", .bw): Color(hex: "#D2CEBF")
        case ("kodak", .cinema): Color(hex: "#E3A734")
        case ("kodak", .slide): Color(hex: "#E3B95B")
        case ("fujifilm", .colorNeg), ("fujifilm", .bw): Color(hex: "#D4DCC9")
        case ("fujifilm", .cinema): Color(hex: "#1A4140")
        case ("fujifilm", .slide): stock.accentColor
        case ("ilford", _): Color(hex: "#D3D2CA")
        case ("cinestill", _): stock.iso == 800 ? Color(hex: "#214565") : Color(hex: "#E9BE5F")
        case ("harman", _): Color(hex: "#D15F46")
        case ("agfa", _): Color(hex: "#D8CFBA")
        default: stock.accentColor
        }
    }

    var band: Color {
        switch family {
        case "kodak": Color(hex: "#A41624")
        case "fujifilm": Color(hex: "#116046")
        case "ilford": Color(hex: "#242729")
        case "cinestill": Color(hex: "#A5242A")
        case "agfa": Color(hex: "#9E2037")
        default: Color(hex: "#202022")
        }
    }

    var stripe: Color {
        let id = stock.id
        if id.contains("portra") {
            if id.contains("push") { return Color(hex: id.hasSuffix("2") ? "#6E2C48" : "#98494A") }
            switch stock.iso {
            case 160: return Color(hex: "#4374A0")
            case 800: return Color(hex: "#AA4A31")
            default: return Color(hex: id.contains("400nc") ? "#618774" : id.contains("400vc") ? "#91334E" : "#B46C37")
            }
        }
        if id.contains("ultramax") { return Color(hex: "#244E9C") }
        if id.contains("velvia") { return Color(hex: "#60265C") }
        if id.contains("hp5") { return Color(hex: "#4D775F") }
        if id.contains("fp4") { return Color(hex: "#4290AB") }
        if id.contains("delta") { return Color(hex: "#A05255") }
        if stock.stockCategory == .cinema && stock.shortCode.hasSuffix("T") { return Color(hex: "#518CD0") }
        if id.contains("vivid") { return Color(hex: "#C56C45") }
        return stock.accentColor
    }

    var ink: Color {
        if (family == "cinestill" && stock.iso == 800) || (family == "fujifilm" && stock.stockCategory == .cinema) {
            return Color(hex: "#FFF6E0")
        }
        return Color(hex: "#201918")
    }

    var bandInk: Color { Color(hex: "#FFF6E0") }
}
