import SwiftUI

enum CameraBodyStyle: String, CaseIterable, Identifiable {
    case hasselblad, rb67, f3, custom
    var id: Self { self }
    var name: String {
        switch self {
        case .hasselblad: "Hasselblad 503"
        case .rb67: "Mamiya RB67"
        case .f3: "Nikon F3"
        case .custom: "自由机身"
        }
    }
    var waist: Bool { self == .hasselblad || self == .rb67 }
    var accent: Color {
        switch self {
        case .hasselblad: Color(red: 0.98, green: 0.74, blue: 0.34)
        case .rb67: Color(red: 1, green: 0.52, blue: 0.22)
        case .f3: Color(red: 1, green: 0.36, blue: 0.29)
        case .custom: .mint
        }
    }
    func apply(to recipe: inout DevelopRecipe, landscape: Bool) {
        switch self {
        case .hasselblad: recipe.aspectRatio = .square6x6
        case .rb67: recipe.aspectRatio = landscape ? .rbLandscape : .rbPortrait
        case .f3: recipe.aspectRatio = .full35
        case .custom: return
        }
        recipe.filmGauge = waist ? .medium120 : .mm35
    }
}

/// Four inward-folding walls, a recessed gate and a brushed metal hinge.
struct FinderHousing: View {
    let style: CameraBodyStyle
    let inset: CGFloat
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, d = inset
            let outer = CGRect(origin: .zero, size: size)
            let silver = style == .hasselblad
            let rim: [Color] = silver ? [.white, Color(white: 0.35), .white, Color(white: 0.45)] :
                [Color(white: 0.4), .black, Color(white: 0.28), .black]
            ctx.fill(Path(roundedRect: outer, cornerRadius: 9), with: .linearGradient(Gradient(colors: rim), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            let b: CGFloat = silver ? 3 : 2
            let p = [CGPoint(x:b,y:b), CGPoint(x:w-b,y:b), CGPoint(x:w-b,y:h-b), CGPoint(x:b,y:h-b)]
            let q = [CGPoint(x:d,y:d), CGPoint(x:w-d,y:d), CGPoint(x:w-d,y:h-d), CGPoint(x:d,y:h-d)]
            for i in 0..<4 {
                let j = (i+1)%4
                var side = Path()
                side.addLines([p[i],p[j],q[j],q[i]])
                side.closeSubpath()
                let start = CGPoint(x:(p[i].x+p[j].x)/2,y:(p[i].y+p[j].y)/2)
                let end = CGPoint(x:(q[i].x+q[j].x)/2,y:(q[i].y+q[j].y)/2)
                let light = [0.13,0.19,0.24,0.10][i]
                ctx.fill(side, with: .linearGradient(Gradient(colors: [Color(white: light), Color(white: 0.038), .black]), startPoint:start,endPoint:end))
                ctx.stroke(side, with:.color(.black),lineWidth:1)
            }
            if style.waist {
                for n in 0..<3 {
                    let x = w*0.35 + CGFloat(n)*w*0.1
                    let hinge = CGRect(x:x,y:4,width:w*0.1-1,height:5)
                    ctx.fill(Path(roundedRect: hinge, cornerRadius:1), with:.linearGradient(Gradient(colors:[.black,Color(white:0.45),.black]),startPoint:CGPoint(x:x,y:4),endPoint:CGPoint(x:x,y:9)))
                }
                for x in [d, w-d] {
                    let y = h-d/2
                    ctx.fill(Path(ellipseIn:CGRect(x:x-3,y:y-3,width:6,height:6)),with:.color(Color(white:0.35)))
                    var slot = Path()
                    slot.addLines([CGPoint(x:x-2,y:y+1),CGPoint(x:x+2,y:y-1)])
                    ctx.stroke(slot,with:.color(.black),lineWidth:1)
                }
            }
            ctx.stroke(Path(outer.insetBy(dx:d-1,dy:d-1)),with:.color(.white.opacity(0.32)),lineWidth:1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .shadow(color: .black, radius: 5, y: 3)
        .allowsHitTesting(false)
    }
}

struct ReleaseButtonFace: View {
    let style: CameraBodyStyle
    let busy: Bool
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [.gray,.white,.gray,.black,.white,.gray], center: .center))
            Circle().fill(Color(white: 0.07)).padding(3)
            ForEach(0..<60, id: \.self) { n in
                Rectangle().fill(.white.opacity(0.3)).frame(width: 1,height: 4)
                    .offset(y: -29).rotationEffect(.degrees(Double(n)*6))
            }
            Circle().fill(LinearGradient(colors: style == .f3 ? [.red,Color(red:0.53,green:0.03,blue:0.01)] : [Color(white:0.97),Color(white:0.52)], startPoint:.topLeading,endPoint:.bottomTrailing)).padding(10)
            Circle().stroke(.black.opacity(0.22),lineWidth:1).padding(14)
            Circle().fill(.black.opacity(0.72)).frame(width:9,height:9)
        }
        .frame(width: 70,height: 70).scaleEffect(busy ? 0.91 : 1)
    }
}
