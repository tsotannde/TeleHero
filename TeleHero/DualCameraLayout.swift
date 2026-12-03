import Foundation
import CoreImage
import CoreGraphics

/// Shared by the live preview and movie writer. Inputs are already oriented.
nonisolated enum DualCameraLayout {
    /// Rotate raw sensor buffers in software; keep live capture connections unchanged.
    static func rotate(_ image: CIImage, clockwiseDegrees: CGFloat) -> CIImage {
        let turn = ((Int((clockwiseDegrees / 90).rounded()) % 4) + 4) % 4
        switch turn {
        case 1: return image.oriented(.right)
        case 2: return image.oriented(.down)
        case 3: return image.oriented(.left)
        default: return image
        }
    }

    static func inset(in canvas: CGSize) -> CGRect {
        let margin = canvas.width * 0.035
        let width = canvas.width * 0.30
        return CGRect(x: canvas.width - margin - width, y: margin,
                      width: width, height: width * 4 / 3)
    }

    static func fill(_ image: CIImage, into rect: CGRect) -> CIImage {
        let source = image.extent
        guard source.width > 0, source.height > 0 else { return image }
        let scale = max(rect.width / source.width, rect.height / source.height)
        let scaled = image.transformed(by: CGAffineTransform(translationX: -source.minX, y: -source.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return scaled.transformed(by: CGAffineTransform(
            translationX: rect.midX - scaled.extent.midX,
            y: rect.midY - scaled.extent.midY)).cropped(to: rect)
    }

    static func frame(back: CIImage, front: CIImage, canvas: CGSize, frontIsMain: Bool) -> CIImage {
        let bounds = CGRect(origin: .zero, size: canvas)
        let inset = inset(in: canvas)
        // Mirror only the selfie feed, in both preview and saved video.
        let selfie = front.transformed(by: CGAffineTransform(translationX: -front.extent.minX, y: -front.extent.minY))
            .transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: front.extent.width, ty: 0))
        let main = fill(frontIsMain ? selfie : back, into: bounds)
        let border = CIImage(color: .white).cropped(to: inset.insetBy(dx: -3, dy: -3))
        return fill(frontIsMain ? back : selfie, into: inset)
            .composited(over: border.composited(over: main)).cropped(to: bounds)
    }
}
