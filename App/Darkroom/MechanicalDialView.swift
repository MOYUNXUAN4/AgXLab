import SwiftUI
import UIKit

/// Tactile knurled mechanical camera dial inspired by Leica M & LUMI 400 with Taptic Engine haptic detents.
struct MechanicalDialView: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let defaultValue: Float
    let formatValue: (Float) -> String
    var accentColor: Color = Color(red: 0.92, green: 0.68, blue: 0.28)
    var onEditingEnded: (() -> Void)? = nil

    @State private var dragStartValue: Float?
    @State private var lastTickIndex: Int?

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let zeroHaptic = UIImpactFeedbackGenerator(style: .rigid)

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.62))

                Spacer()

                Button {
                    resetToDefault()
                } label: {
                    Text(formatValue(value))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(abs(value - defaultValue) < step * 0.4 ? .white.opacity(0.85) : accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let tickSpacing: CGFloat = 10
                let totalSteps = max(1, Int(round((range.upperBound - range.lowerBound) / step)))
                let currentStep = CGFloat((value - range.lowerBound) / step)
                let centerX = width * 0.5

                ZStack {
                    // Brushed anodized aluminum wheel recess
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(white: 0.08),
                                    Color(white: 0.14),
                                    Color(white: 0.08)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        )

                    // Knurled tick ruler
                    Canvas { ctx, size in
                        let midY = size.height * 0.5
                        let visibleCount = Int(size.width / tickSpacing) + 4
                        let startIdx = max(0, Int(floor(currentStep)) - visibleCount / 2)
                        let endIdx = min(totalSteps, Int(ceil(currentStep)) + visibleCount / 2)
                        let defaultStepIdx = Int(round((defaultValue - range.lowerBound) / step))

                        for i in startIdx...endIdx {
                            let dx = (CGFloat(i) - currentStep) * tickSpacing
                            let x = centerX + dx
                            guard x >= 6 && x <= size.width - 6 else { continue }

                            let distNorm = abs(dx) / (size.width * 0.5)
                            let alpha = max(0.08, 1.0 - pow(distNorm, 1.5))

                            let isDefault = (i == defaultStepIdx)
                            let isMajor = (i % 5 == 0)
                            let tickH: CGFloat = isDefault ? 18 : (isMajor ? 14 : 8)
                            let lineW: CGFloat = isDefault ? 2.0 : (isMajor ? 1.5 : 1.0)
                            let color: Color = isDefault
                                ? accentColor.opacity(alpha)
                                : Color.white.opacity((isMajor ? 0.72 : 0.34) * alpha)

                            var path = Path()
                            path.move(to: CGPoint(x: x, y: midY - tickH * 0.5))
                            path.addLine(to: CGPoint(x: x, y: midY + tickH * 0.5))
                            ctx.stroke(path, with: .color(color), lineWidth: lineW)
                        }
                    }

                    // Center brass/amber index needle
                    Rectangle()
                        .fill(accentColor)
                        .frame(width: 2, height: 24)
                        .shadow(color: accentColor.opacity(0.6), radius: 3)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { drag in
                            if dragStartValue == nil {
                                dragStartValue = value
                                lastTickIndex = Int(round((value - range.lowerBound) / step))
                                lightHaptic.prepare()
                                zeroHaptic.prepare()
                            }
                            guard let startVal = dragStartValue else { return }
                            let deltaSteps = -Float(drag.translation.width / tickSpacing)
                            let raw = startVal + deltaSteps * step
                            let clamped = min(range.upperBound, max(range.lowerBound, raw))
                            let snapped = (round((clamped - range.lowerBound) / step) * step) + range.lowerBound
                            let clampedSnapped = min(range.upperBound, max(range.lowerBound, snapped))
                            let newIdx = Int(round((clampedSnapped - range.lowerBound) / step))

                            if newIdx != lastTickIndex {
                                lastTickIndex = newIdx
                                value = clampedSnapped
                                if abs(clampedSnapped - defaultValue) < step * 0.45 {
                                    zeroHaptic.impactOccurred()
                                } else {
                                    lightHaptic.impactOccurred(intensity: 0.55)
                                }
                            }
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            lastTickIndex = nil
                            onEditingEnded?()
                        }
                )
                .onTapGesture(count: 2) {
                    resetToDefault()
                }
            }
            .frame(height: 36)
        }
    }

    private func resetToDefault() {
        zeroHaptic.impactOccurred()
        value = defaultValue
        onEditingEnded?()
    }
}
