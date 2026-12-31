import SwiftUI

struct MaskHandles: View {
    @Binding var post: PostAdjustments

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let cx = CGFloat(post.maskX)*w, cy = CGFloat(post.maskY)*h
            let r = CGFloat(post.maskRadius)
            ZStack {
                Canvas { context, size in
                    let angle = CGFloat(post.maskAngle) * .pi / 180
                    var path = Path()
                    if post.maskMode == 1 {
                        path.addEllipse(in:CGRect(x:cx-r*w,y:cy-r*h,width:2*r*w,height:2*r*h))
                    } else {
                        let dx = -sin(angle)*w*2, dy = cos(angle)*h*2
                        path.addLines([CGPoint(x:cx-dx,y:cy-dy),CGPoint(x:cx+dx,y:cy+dy)])
                    }
                    context.stroke(path,with:.color(.black.opacity(0.55)),lineWidth:2)
                    context.stroke(path,with:.color(.white),style:StrokeStyle(lineWidth:1,dash:[5,3]))
                }
                Circle().fill(.orange).frame(width:14,height:14)
                    .overlay(Circle().stroke(.white,lineWidth:2))
                    .shadow(radius:2).position(x:cx,y:cy)
            }
            .clipped().contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance:0).onChanged { value in
                post.maskX = Float(min(1,max(0,value.location.x/max(1,w))))
                post.maskY = Float(min(1,max(0,value.location.y/max(1,h))))
            })
        }
    }
}

struct LayerStrip: View {
    @Binding var post: PostAdjustments
    var body: some View {
        HStack {
            Menu {
                ForEach(post.otherMasks.indices, id:\.self) { index in
                    Button("图层 \(index+1) · " + (post.otherMasks[index].mode == 1 ? "径向" : "线性")) {
                        guard post.otherMasks.indices.contains(index) else { return }
                        let selected = post.otherMasks.remove(at:index)
                        if post.maskMode != 0 { post.otherMasks.append(post.activeMask) }
                        post.activeMask = selected
                    }
                }
            } label: {
                Label("切换图层 (\(post.otherMasks.count + (post.maskMode == 0 ? 0 : 1))/8)",systemImage:"square.3.layers.3d")
            }.disabled(post.otherMasks.isEmpty)
            Spacer()
            Button {
                if post.maskMode != 0 { post.otherMasks.append(post.activeMask) }
                post.activeMask = LocalAdjustment(mode:1)
            } label: { Label("新建",systemImage:"plus") }
            .disabled(post.otherMasks.count >= 7 && post.maskMode != 0)
            Button {
                let previous = post.otherMasks.popLast()
                post.activeMask = previous ?? LocalAdjustment()
            } label: { Image(systemName:"trash").frame(width:36,height:32) }
            .disabled(post.maskMode == 0).accessibilityLabel("删除当前蒙版")
        }.font(.caption).padding(.horizontal,16)
    }
}

struct PreviewHistogram: View {
    let image: UIImage
    @State private var bins: [[Int]] = []
    var body: some View {
        Canvas { ctx, size in
            ctx.blendMode = .screen
            let peak = max(1,bins.flatMap { $0 }.max() ?? 1)
            for (c,row) in bins.enumerated() {
                var path = Path()
                path.move(to:CGPoint(x:0,y:size.height))
                for (i,n) in row.enumerated() {
                    let level = sqrt(CGFloat(n)/CGFloat(peak))
                    path.addLine(to:CGPoint(x:CGFloat(i)*size.width/63,y:size.height*(1-level)))
                }
                path.addLine(to:CGPoint(x:size.width,y:size.height))
                path.closeSubpath()
                ctx.fill(path,with:.color([Color.red,Color.green,Color.blue][c].opacity(0.8)))
            }
        }
        .frame(width:128,height:54).padding(5)
        .background(.black.opacity(0.7),in:RoundedRectangle(cornerRadius:5))
        .allowsHitTesting(false)
        .task(id:ObjectIdentifier(image)) {
            guard let cg = image.cgImage else { return }
            let result = await Task.detached(priority:.utility) { Self.sample(cg) }.value
            if !Task.isCancelled { bins = result }
        }
    }

    private nonisolated static func sample(_ image: CGImage) -> [[Int]] {
        let width = 160, height = 120
        guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,
            bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            let data = ctx.data else { return [] }
        ctx.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        let bytes = data.assumingMemoryBound(to:UInt8.self)
        var result = Array(repeating:Array(repeating:0,count:64),count:3)
        for i in 0..<(width*height) {
            for c in 0..<3 { result[c][Int(bytes[i*4+c]) >> 2] += 1 }
        }
        return result
    }
}
