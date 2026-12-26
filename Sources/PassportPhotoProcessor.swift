import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

enum ProcessingError: LocalizedError {
    case invalidImage
    case noPersonDetected
    case maskFailed

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "That image couldn't be read. Try another photo."
        case .noPersonDetected: return "No person was found in the photo. Make sure your face is clearly visible."
        case .maskFailed: return "We couldn't separate you from the background. Try better lighting."
        }
    }
}

/// A photo ready to crop: the source, the image to draw and the face found in it.
struct PreparedPhoto {
    let source: CGImage
    /// The source itself, or the person on a transparent background.
    let image: CGImage
    let face: FaceInfo
    let replacedBackground: Bool
}

/// Turns an arbitrary selfie into a compliant passport photo:
/// 1. Isolates the person with a Vision foreground mask (removes background + distractors).
/// 2. Crops & scales around the detected face to the chosen spec at 300 DPI, with the user's edits.
/// 3. Places the person on a pure white background.
///
/// With `replaceBackground` off, step 1 is skipped and the original pixels are kept
/// (for photos already taken against a plain white wall, and for countries such as the US,
/// UK and Singapore that do not accept digitally altered photos).
///
/// Every result carries a photo check (pose, expression, framing, lighting, background).
struct PassportPhotoProcessor {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// The slow part: finds the face and, if asked, cuts the person out. Reused while the user edits.
    func prepare(_ input: UIImage, replaceBackground: Bool) async throws -> PreparedPhoto {
        try await Task.detached(priority: .userInitiated) {
            guard let source = input.normalizedUp()?.cgImage else { throw ProcessingError.invalidImage }
            let face = FaceInfo.detect(in: source)
            let image = replaceBackground ? try Self.cutOutPerson(from: source) : source
            return PreparedPhoto(source: source, image: image, face: face, replacedBackground: replaceBackground)
        }.value
    }

    /// The finished photo with its checks.
    func finish(_ prepared: PreparedPhoto, spec: PhotoSpec, edits: PhotoEdits = PhotoEdits()) async -> ProcessedPhoto {
        await Task.detached(priority: .userInitiated) {
            let photo = Self.render(prepared, spec: spec, edits: edits)
            guard let output = photo.cgImage else { return ProcessedPhoto(image: photo, checks: []) }
            let crop = Self.automaticCrop(prepared, spec: spec)
            let checks = PhotoChecker.checks(
                face: prepared.face, source: prepared.source, output: output, spec: spec,
                replacedBackground: prepared.replacedBackground, edits: edits,
                cropRect: crop.ideal, placedRect: edits.cropRect(from: crop.placed))
            return ProcessedPhoto(image: photo, checks: checks)
        }.value
    }

    /// The crop that meets the country's head size and eye line (`ideal`), and the one used (`placed`),
    /// which is shifted to stay inside the photo when the original background is kept.
    static func automaticCrop(_ prepared: PreparedPhoto, spec: PhotoSpec) -> (ideal: CGRect, placed: CGRect) {
        let size = CGSize(width: prepared.source.width, height: prepared.source.height)
        let ideal = faceAwareCropRect(face: prepared.face, imageSize: size, spec: spec)
        return (ideal, prepared.replacedBackground ? ideal : clampedInside(ideal, imageSize: size))
    }

    /// Vision foreground mask: the person on a transparent background.
    private static func cutOutPerson(from cgImage: CGImage) throws -> CGImage {
        let ciImage = CIImage(cgImage: cgImage)
        let extent = ciImage.extent
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        let maskRequest = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([maskRequest])
        guard let maskResult = maskRequest.results?.first,
              !maskResult.allInstances.isEmpty else {
            throw ProcessingError.noPersonDetected
        }
        let maskBuffer: CVPixelBuffer
        do {
            maskBuffer = try maskResult.generateScaledMaskForImage(
                forInstances: maskResult.allInstances,
                from: handler
            )
        } catch {
            throw ProcessingError.maskFailed
        }

        var maskCI = CIImage(cvPixelBuffer: maskBuffer)
        // Match the mask extent to the source image extent.
        if maskCI.extent.size != extent.size {
            let sx = extent.width / maskCI.extent.width
            let sy = extent.height / maskCI.extent.height
            maskCI = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        }
        // Soften the mask edge slightly for a clean, natural cut-out.
        let softMask = maskCI
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.2])
            .cropped(to: extent)

        let cutOut = ciImage.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: extent),
            kCIInputMaskImageKey: softMask
        ])
        guard let result = ciContext.createCGImage(cutOut, from: extent) else {
            throw ProcessingError.maskFailed
        }
        return result
    }

    /// Computes the crop rectangle in TOP-LEFT pixel coordinates.
    private static func faceAwareCropRect(face: FaceInfo, imageSize: CGSize, spec: PhotoSpec) -> CGRect {
        guard let faceTL = face.faceRect else {
            // Fallback: centered crop to the spec aspect ratio.
            return centeredCrop(imageSize: imageSize, spec: spec)
        }

        // The detected face rect ≈ brow→chin. Extend ~1.5x to approximate crown→chin (full head).
        let headHeight = faceTL.height * 1.5
        let cropHeight = headHeight / spec.headHeightFraction
        let cropWidth = cropHeight * spec.aspectRatio

        // Eye line ~40% down from the top of the face rect.
        let eyeY = faceTL.minY + faceTL.height * 0.40
        let faceCenterX = faceTL.midX

        let cropTop = eyeY - cropHeight * (1 - spec.eyeLineFromBottom)
        let cropLeft = faceCenterX - cropWidth / 2

        return CGRect(x: cropLeft, y: cropTop, width: cropWidth, height: cropHeight)
    }

    /// Shifts the crop so it stays inside the photo (no white bars over the original background).
    /// A crop larger than the photo is left as is.
    private static func clampedInside(_ rect: CGRect, imageSize: CGSize) -> CGRect {
        var r = rect
        if r.width <= imageSize.width {
            r.origin.x = min(max(r.minX, 0), imageSize.width - r.width)
        }
        if r.height <= imageSize.height {
            r.origin.y = min(max(r.minY, 0), imageSize.height - r.height)
        }
        return r
    }

    private static func centeredCrop(imageSize: CGSize, spec: PhotoSpec) -> CGRect {
        let W = imageSize.width
        let H = imageSize.height
        let targetAR = spec.aspectRatio
        var cropW = W
        var cropH = cropW / targetAR
        if cropH > H {
            cropH = H
            cropW = cropH * targetAR
        }
        return CGRect(x: (W - cropW) / 2, y: (H - cropH) / 2, width: cropW, height: cropH)
    }

    /// Draws the photo on a white canvas of the exact output size: automatic crop, then the
    /// user's zoom, position and straightening, then the filter. The white stays white.
    static func render(_ prepared: PreparedPhoto, spec: PhotoSpec, edits: PhotoEdits) -> UIImage {
        let crop = automaticCrop(prepared, spec: spec).placed
        let size = spec.pixelSize
        let bounds = CGRect(origin: .zero, size: size)
        let scale = size.height / crop.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false

        let person = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .high
            cg.translateBy(x: size.width / 2 + edits.offsetX * size.width * edits.zoom,
                           y: size.height / 2 + edits.offsetY * size.height * edits.zoom)
            cg.rotate(by: edits.straighten * .pi / 180)
            cg.scaleBy(x: edits.zoom, y: edits.zoom)
            UIImage(cgImage: prepared.image).draw(in: CGRect(
                x: -crop.midX * scale, y: -crop.midY * scale,
                width: CGFloat(prepared.image.width) * scale, height: CGFloat(prepared.image.height) * scale))
        }
        let filtered = person.cgImage.map { UIImage(cgImage: edits.filter.apply(to: $0)) } ?? person

        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(bounds)
            filtered.draw(in: bounds)
        }
    }
}

extension UIImage {
    /// Limits the longest side to `maxSide` pixels, upright, so photos kept in the app stay small.
    func limited(to maxSide: CGFloat) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, maxSide / max(pixels.width, pixels.height, 1))
        guard ratio < 1 else { return normalizedUp() ?? self }
        let target = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Redraws the image with orientation baked in so `cgImage` is upright (.up).
    func normalizedUp() -> UIImage? {
        if imageOrientation == .up { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let result = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
        return result
    }
}
