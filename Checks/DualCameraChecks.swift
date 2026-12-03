import Foundation
import AVFoundation
import CoreImage
import CoreGraphics

@main struct DualCameraChecks {
    static let context = CIContext()
    static func check(_ value: @autoclosure () -> Bool, _ message: String) {
        guard value() else { fatalError(message) }
    }
    static func rgb(_ image: CIImage, _ point: CGPoint) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &bytes, rowBytes: 4,
                       bounds: CGRect(x: point.x, y: point.y, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        return bytes
    }
    static func assertColor(_ image: CIImage, _ point: CGPoint, _ channel: Int, _ message: String) {
        let p = rgb(image, point)
        check(p[channel] > 200 && p[(channel + 1) % 3] < 45 && p[(channel + 2) % 3] < 45, message + " \(p)")
    }
    static func main() async throws {
        let back = CIImage(color: CIColor(red: 0, green: 1, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 720, height: 1280))
        let frontBounds = CGRect(x: 0, y: 0, width: 600, height: 800)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 800))
        let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 300, y: 0, width: 300, height: 800))
        let front = red.composited(over: blue).cropped(to: frontBounds)
        for degrees in [0.0, 90, 180, 270, 90, 0] {
            let rotated = DualCameraLayout.rotate(front, clockwiseDegrees: degrees)
            let expected = degrees == 90 || degrees == 270 ? CGSize(width: 800, height: 600) : frontBounds.size
            check(rotated.extent.size == expected, "Sensor rotation dimensions at \(degrees)")
            let restored = DualCameraLayout.rotate(rotated, clockwiseDegrees: -degrees)
            assertColor(restored, CGPoint(x: 100, y: 400), 0, "Rotation preserves left-side content")
            assertColor(restored, CGPoint(x: 500, y: 400), 2, "Rotation preserves right-side content")
            let canvas = degrees == 90 || degrees == 270 ? CGSize(width: 720, height: 1280) : CGSize(width: 1280, height: 720)
            let composite = DualCameraLayout.frame(back: DualCameraLayout.rotate(back, clockwiseDegrees: degrees), front: rotated, canvas: canvas, frontIsMain: false)
            assertColor(composite, CGPoint(x: 20, y: canvas.height / 2), 1, "Rear remains visible after rotation")
            let inset = DualCameraLayout.inset(in: canvas)
            let pixel = rgb(composite, CGPoint(x: inset.midX - 20, y: inset.midY - 20))
            check(pixel[0] > 200 || pixel[2] > 200, "Front remains visible after rotation")
            try await movieCheck(composite, size: canvas, checkMirroring: false)
        }
        for size in [CGSize(width: 720, height: 1280), CGSize(width: 1280, height: 720)] {
            let inset = DualCameraLayout.inset(in: size)
            check(CGRect(origin: .zero, size: size).contains(inset), "Inset must stay inside frame")
            let frame = DualCameraLayout.frame(back: back, front: front, canvas: size, frontIsMain: false)
            check(frame.extent.size == size, "Canvas dimensions")
            assertColor(frame, CGPoint(x: 20, y: size.height / 2), 1, "Rear must fill background")
            assertColor(frame, CGPoint(x: inset.minX + inset.width * 0.2, y: inset.midY), 2, "Selfie is mirrored on left")
            assertColor(frame, CGPoint(x: inset.minX + inset.width * 0.8, y: inset.midY), 0, "Selfie is mirrored on right")
            let swapped = DualCameraLayout.frame(back: back, front: front, canvas: size, frontIsMain: true)
            assertColor(swapped, CGPoint(x: inset.midX, y: inset.midY), 1, "Swap puts rear in inset")
            assertColor(swapped, CGPoint(x: size.width * 0.2, y: size.height * 0.7), 2, "Swap puts mirrored selfie in main")
            try await movieCheck(frame, size: size)
        }
        print("PASS: repeated quarter-turn rotation, sensor content preservation, portrait/landscape, rear fill, inset bounds, mirrored selfie, swapped feeds, encoded and decoded movies")
    }
    static func movieCheck(_ image: CIImage, size: CGSize, checkMirroring: Bool = true) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dual-check-\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let attributes: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height), kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        writer.add(input); check(writer.startWriting(), "Start writer"); writer.startSession(atSourceTime: .zero)
        for frame in 0..<15 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pixels: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, attributes as CFDictionary, &pixels)
            guard let pixels else { fatalError("Allocate pixels") }
            context.render(image, to: pixels)
            check(adaptor.append(pixels, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)), "Append movie frame")
        }
        input.markAsFinished(); await writer.finishWriting(); check(writer.status == .completed, "Complete movie")
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        check(duration.seconds > 0.4, "Movie duration")
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let decoded = try await generator.image(at: CMTime(value: 5, timescale: 30)).image
        check(decoded.width == Int(size.width) && decoded.height == Int(size.height), "Encoded dimensions")
        let result = CIImage(cgImage: decoded)
        assertColor(result, CGPoint(x: 20, y: size.height / 2), 1, "Movie retained rear")
        let inset = DualCameraLayout.inset(in: size)
        if checkMirroring {
            assertColor(result, CGPoint(x: inset.minX + inset.width * 0.2, y: inset.midY), 2, "Movie retained front")
        } else {
            let pixel = rgb(result, CGPoint(x: inset.midX - 20, y: inset.midY - 20))
            check(pixel[0] > 200 || pixel[2] > 200, "Rotated movie retained front")
        }
    }
}
