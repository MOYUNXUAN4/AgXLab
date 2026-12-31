import SwiftUI

struct StyleStrengthSlider: View {
    @Binding var value: Float
    var body: some View {
        HStack(spacing: 10) {
            Text("风格强度").font(.system(size: 12, weight: .semibold))
            Button("原图") { value = 0 }
                .foregroundStyle(value == 0 ? Color.orange : Color.secondary)
                .font(.caption)
                .frame(minHeight: 36)
                .accessibilityLabel("归零，保留构图和仿制修复")
            Slider(value: $value, in: 0...100, step: 1) {
                Text("风格强度")
            }
            .tint(Color(red: 0.92,green: 0.68,blue: 0.28))
            .accessibilityValue("\(Int(value.rounded()))%")
            Button {
                value = 100
            } label: {
                Text("\(Int(value.rounded()))%")
                    .font(.system(size: 13,weight: .bold,design: .monospaced))
                    .frame(width: 46,height: 36,alignment: .trailing)
            }.accessibilityLabel("恢复百分之百风格强度")
        }
        .buttonStyle(.plain)
    }
}
