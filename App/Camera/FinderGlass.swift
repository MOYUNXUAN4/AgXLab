import SwiftUI

struct FinderGlass: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for t: CGFloat in [1.0/3.0, 2.0/3.0] {
                let x = size.width*t, y = size.height*t
                lines.addLines([CGPoint(x:x,y:0),CGPoint(x:x,y:size.height)])
                lines.addLines([CGPoint(x:0,y:y),CGPoint(x:size.width,y:y)])
            }
            context.stroke(lines,with:.color(.black.opacity(0.12)),lineWidth:1.2)
            context.stroke(lines,with:.color(.white.opacity(0.36)),lineWidth:0.6)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
