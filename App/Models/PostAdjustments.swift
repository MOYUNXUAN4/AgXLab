import Foundation

struct LocalAdjustment: Codable, Equatable {
    var x: Float = 0.5, y: Float = 0.5, radius: Float = 0.25, feather: Float = 0.6
    var angle: Float = 0, exposure: Float = 0, saturation: Float = 0
    var mode: Int = 0
    var invert = false
    var values: [Float] { [x, y, radius, feather, angle, exposure, saturation, Float(mode), invert ? 1 : 0] }
}

struct PostAdjustments: Codable, Equatable {
    private var nightAmount: Float?
    var nightDenoise: Float {
        get { min(1, max(0, nightAmount ?? 0)) }
        set { nightAmount = newValue > 0 ? min(1, newValue) : nil }
    }
    var neutralBase = false
    var originalAspect = false
    var spots: [CloneSpot] = []
    var contrast: Float = 0, highlights: Float = 0, shadows: Float = 0, whites: Float = 0, blacks: Float = 0
    var vibrance: Float = 0, saturation: Float = 0, clarity: Float = 0, texture: Float = 0
    var dehaze: Float = 0, vignette: Float = 0, sharpness: Float = 0, noise: Float = 0, colorNoise: Float = 0
    var straighten: Float = 0, zoom: Float = 1, shiftX: Float = 0, shiftY: Float = 0
    var vertical: Float = 0, horizontal: Float = 0
    var maskX: Float = 0.5, maskY: Float = 0.5, maskRadius: Float = 0.25, maskFeather: Float = 0.6
    var maskAngle: Float = 0, maskExposure: Float = 0, maskSaturation: Float = 0
    var maskMode = 0
    var maskInvert = false
    var otherMasks: [LocalAdjustment] = []
    var curves: [[Float]] = Array(repeating: [0,0.25,0.5,0.75,1], count: 4)
    var mixer: [[Float]] = Array(repeating: [0,0,0], count: 8)
    var grading: [[Float]] = Array(repeating: [0,0,0], count: 3)
    static let neutral = PostAdjustments()

    var activeMask: LocalAdjustment {
        get {
            LocalAdjustment(x:maskX, y:maskY, radius:maskRadius, feather:maskFeather,
                            angle:maskAngle, exposure:maskExposure, saturation:maskSaturation,
                            mode:maskMode, invert:maskInvert)
        }
        set {
            maskX = newValue.x
            maskY = newValue.y
            maskRadius = newValue.radius
            maskFeather = newValue.feather
            maskAngle = newValue.angle
            maskExposure = newValue.exposure
            maskSaturation = newValue.saturation
            maskMode = newValue.mode
            maskInvert = newValue.invert
        }
    }

    // Both exposure and print kernels consume this same fixed layout.
    var metalValues: [Float] {
        var p: [Float] = [contrast, highlights, shadows, whites, blacks, vibrance, saturation,
                          clarity, texture, dehaze, vignette, sharpness, noise, colorNoise,
                          straighten, zoom, shiftX, shiftY, vertical, horizontal]
        p += activeMask.values
        p.append(self == Self.neutral ? 0 : 1)
        p += curves.joined()
        p += mixer.joined()
        p += grading.joined()
        let masks = otherMasks.prefix(7)
        p.append(Float(masks.count))
        for mask in masks { p += mask.values }
        p += Array(repeating: Float.zero, count: (7 - masks.count) * 9)
        p.append(neutralBase ? 1 : 0)
        let marks = spots.prefix(24)
        p.append(Float(marks.count))
        for mark in marks { p += mark.values }
        p += Array(repeating: Float.zero, count: (24 - marks.count) * 7)
        p.append(nightDenoise)
        return p
    }

    var validLayout: Bool {
        curves.count == 4 && curves.allSatisfy { $0.count == 5 } &&
        mixer.count == 8 && mixer.allSatisfy { $0.count == 3 } &&
        grading.count == 3 && grading.allSatisfy { $0.count == 3 } &&
        (0...2).contains(maskMode) && otherMasks.count <= 7 && spots.count <= 24
    }
}
