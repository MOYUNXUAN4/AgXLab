import SwiftUI

struct CloneSpot: Codable, Equatable {
    var x: Float = 0.5, y: Float = 0.5, sourceX: Float = 0.35, sourceY: Float = 0.5
    var radius: Float = 0.04, feather: Float = 0.4, opacity: Float = 1
    var values: [Float] { [x,y,sourceX,sourceY,radius,feather,opacity] }
}

struct CloneControls: View {
    @Binding var post: PostAdjustments
    @Binding var pickingSource: Bool
    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Button("添加修复点") {
                    post.spots.append(CloneSpot())
                    pickingSource = false
                }.disabled(post.spots.count >= 24)
                Spacer()
                Text("\(post.spots.count) / 24").monospacedDigit()
                Spacer()
                Button("删除末点") {
                    if !post.spots.isEmpty { post.spots.removeLast() }
                }.disabled(post.spots.isEmpty)
            }
            if let spot = post.spots.last {
                Picker("仿制位置",selection:$pickingSource) {
                    Text("修复位置 · 橙").tag(false)
                    Text("取样位置 · 青").tag(true)
                }.pickerStyle(.segmented)
                Text("在画面上拖动定位，仿制取样区域的原始像素。").foregroundStyle(.secondary)
                row("半径",spot.radius,0.003...0.2,\.radius)
                row("羽化",spot.feather,0...1,\.feather)
                row("不透明度",spot.opacity,0...1,\.opacity)
            } else {
                Text("添加修复点后，分别指定瑕疵和干净的取样区域。").foregroundStyle(.secondary)
                Spacer()
            }
        }.font(.caption).padding(.horizontal,16)
    }
    private func row(_ title:String,_ current:Float,_ range:ClosedRange<Float>,_ key:WritableKeyPath<CloneSpot,Float>) -> some View {
        HStack {
            Text(title).frame(width:55,alignment:.leading)
            Slider(value:Binding(get:{ current },set:{ value in
                guard let i = post.spots.indices.last else { return }
                post.spots[i][keyPath:key] = value
            }),in:range)
            Text(String(format:"%.1f%%",current*100)).monospacedDigit().frame(width:54)
        }
    }
}

struct CloneHandles: View {
    @Binding var post: PostAdjustments
    let pickingSource: Bool
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if let spot = post.spots.last {
                let radius = CGFloat(spot.radius)*min(size.width,size.height)
                let dest = CGPoint(x:CGFloat(spot.x)*size.width,y:CGFloat(spot.y)*size.height)
                let source = CGPoint(x:CGFloat(spot.sourceX)*size.width,y:CGFloat(spot.sourceY)*size.height)
                Canvas { ctx,_ in
                    var line = Path()
                    line.addLines([source,dest])
                    ctx.stroke(line,with:.color(.white),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                    for pt in [source,dest] {
                        let ring = Path(ellipseIn:CGRect(x:pt.x-radius,y:pt.y-radius,width:radius*2,height:radius*2))
                        ctx.stroke(ring,with:.color(pt == dest ? .orange : .cyan),lineWidth:2)
                    }
                }.clipped().contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance:0).onChanged { event in
                    guard let i = post.spots.indices.last else { return }
                    let x = Float(max(0,min(1,event.location.x/max(1,size.width))))
                    let y = Float(max(0,min(1,event.location.y/max(1,size.height))))
                    if pickingSource {
                        post.spots[i].sourceX = x
                        post.spots[i].sourceY = y
                    } else {
                        post.spots[i].x = x
                        post.spots[i].y = y
                    }
                })
            }
        }
    }
}
