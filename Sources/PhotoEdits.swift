import CoreGraphics
import CoreImage
import Foundation

/// Colour filters. The matrices match the Android app, so a photo looks the same on both.
enum PhotoFilter: String, Codable, CaseIterable, Identifiable {
    case original, bright, contrast, vivid, warm, cool, mono

    var id: Self { self }

    var title: String {
        switch self {
        case .original: return "Original"
        case .bright: return "Bright"
        case .contrast: return "Contrast"
        case .vivid: return "Vivid"
        case .warm: return "Warm"
        case .cool: return "Cool"
        case .mono: return "B&W"
        }
    }

    /// Red, green and blue rows: three channel weights and an offset (0 to 1). Nil keeps the photo as it is.
    var matrix: [[CGFloat]]? {
        switch self {
        case .original: return nil
        case .bright: return [[1.08, 0, 0, 0.055], [0, 1.08, 0, 0.055], [0, 0, 1.08, 0.055]]
        case .contrast: return [[1.18, 0, 0, -0.09], [0, 1.18, 0, -0.09], [0, 0, 1.18, -0.09]]
        case .vivid: return Self.saturation(1.3)
        case .warm: return [[1.06, 0, 0, 0], [0, 1, 0, 0], [0, 0, 0.9, 0]]
        case .cool: return [[0.92, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1.07, 0]]
        case .mono: return Self.saturation(0)
        }
    }

    private static func saturation(_ s: CGFloat) -> [[CGFloat]] {
        let r = 0.213 * (1 - s), g = 0.715 * (1 - s), b = 0.072 * (1 - s)
        return [[r + s, g, b, 0], [r, g + s, b, 0], [r, g, b + s, 0]]
    }

    /// No colour management, so the matrix works on the photo's own values, as on Android.
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Applies the filter. Transparent areas stay transparent.
    func apply(to image: CGImage) -> CGImage {
        guard let m = matrix else { return image }
        let input = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        func row(_ i: Int) -> CIVector { CIVector(x: m[i][0], y: m[i][1], z: m[i][2], w: 0) }
        let output = input.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": row(0), "inputGVector": row(1), "inputBVector": row(2),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: m[0][3], y: m[1][3], z: m[2][3], w: 0),
        ]).applyingFilter("CIColorClamp")
        let space = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        return Self.context.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: space) ?? image
    }
}

/// What the user changed by hand, on top of the automatic crop.
struct PhotoEdits: Codable, Equatable {
    static let zoomRange: ClosedRange<Double> = 0.5...3
    static let straightenRange: ClosedRange<Double> = -15...15
    static let offsetLimit = 0.6

    /// 1 is the automatic size.
    var zoom = 1.0
    /// How far the photo is moved, as a fraction of the frame at zoom 1.
    var offsetX = 0.0
    var offsetY = 0.0
    /// Clockwise degrees.
    var straighten = 0.0
    var filter = PhotoFilter.original

    var changesCrop: Bool { zoom != 1 || offsetX != 0 || offsetY != 0 || straighten != 0 }

    mutating func resetCrop() {
        self = PhotoEdits(filter: filter)
    }

    mutating func move(x: Double, y: Double) {
        offsetX = min(max(offsetX + x / zoom, -Self.offsetLimit), Self.offsetLimit)
        offsetY = min(max(offsetY + y / zoom, -Self.offsetLimit), Self.offsetLimit)
    }

    /// The part of the photo inside the frame, before straightening, given the automatic crop.
    func cropRect(from base: CGRect) -> CGRect {
        guard changesCrop else { return base }
        let angle = -straighten * .pi / 180
        let dx = -offsetX * base.width, dy = -offsetY * base.height
        let centre = CGPoint(x: base.midX + dx * cos(angle) - dy * sin(angle),
                             y: base.midY + dx * sin(angle) + dy * cos(angle))
        let w = base.width / zoom, h = base.height / zoom
        return CGRect(x: centre.x - w / 2, y: centre.y - h / 2, width: w, height: h)
    }
}
