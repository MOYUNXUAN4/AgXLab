import SwiftUI

struct ReleaseButtonFace: View {
    let busy: Bool
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [.gray,.white,.gray,.black,.white,.gray], center: .center))
            Circle().fill(Color(white: 0.07)).padding(3)
            ForEach(0..<60, id: \.self) { n in
                Rectangle().fill(.white.opacity(0.3)).frame(width: 1,height: 4)
                    .offset(y: -29).rotationEffect(.degrees(Double(n)*6))
            }
            Circle().fill(LinearGradient(colors: [Color(white:0.97),Color(white:0.52)], startPoint:.topLeading,endPoint:.bottomTrailing)).padding(10)
            Circle().stroke(.black.opacity(0.22),lineWidth:1).padding(14)
            Circle().fill(.black.opacity(0.72)).frame(width:9,height:9)
        }
        .frame(width: 70,height: 70).scaleEffect(busy ? 0.91 : 1)
    }
}
