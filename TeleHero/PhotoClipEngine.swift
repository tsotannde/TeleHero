import Foundation
import AVFoundation
import ImageIO
import CoreGraphics
import CoreVideo
import UniformTypeIdentifiers

enum PhotoClipFailure: LocalizedError {
    case unreadable, tooLarge, encoding
    var errorDescription: String? {
        switch self {
        case .unreadable: "This image couldn't be opened. Try a JPEG, PNG, HEIC, or another supported still image."
        case .tooLarge: "This image is too large to import. Choose an image smaller than 100 MB."
        case .encoding: "The image couldn't be prepared for the timeline. Your existing project is unchanged."
        }
    }
}

// ImageIO applies EXIF orientation and downsamples before decoding. The local,
// static H.264 representation uses the same trim/transform/export path as videos.
// Sparse repeated frames keep a 30-second editable image source small on disk.
enum PhotoClipEngine {
    static func isImage(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType, type.conforms(to: .image) { return true }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }
    nonisolated static func render(_ source: URL, to output: URL) async throws {
        if let bytes = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 100_000_000 { throw PhotoClipFailure.tooLarge }
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3840,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw PhotoClipFailure.unreadable }
        let width = max(2, image.width / 2 * 2), height = max(2, image.height / 2 * 2)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000, AVVideoExpectedSourceFrameRateKey: 30]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw PhotoClipFailure.encoding }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? PhotoClipFailure.encoding }
        writer.startSession(atSourceTime: .zero)
        do {
            var optional: CVPixelBuffer?
            guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &optional) == kCVReturnSuccess,
                  let buffer = optional else { throw PhotoClipFailure.encoding }
            CVPixelBufferLockBaseAddress(buffer, [])
            guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { CVPixelBufferUnlockBaseAddress(buffer, []); throw PhotoClipFailure.encoding }
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            for index in 0...30 {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? PhotoClipFailure.encoding }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let time = index == 30 ? CMTime(value: 899, timescale: 30) : CMTime(seconds: Double(index), preferredTimescale: 30)
                guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? PhotoClipFailure.encoding }
            }
            writer.endSession(atSourceTime: CMTime(seconds: 30, preferredTimescale: 30)); input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? PhotoClipFailure.encoding }
        } catch { writer.cancelWriting(); try? FileManager.default.removeItem(at: output); throw error }
    }
}

extension EditDocument {
    func importImage(url: URL, name: String) async throws -> UUID {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let folder = directory.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appendingPathComponent(UUID().uuidString + ".mov")
        do {
            try await Task.detached(priority: .userInitiated) { try await PhotoClipEngine.render(url, to: output) }.value
            var media = try await SequenceEngine.inspect(output, name: name)
            media.filename = output.lastPathComponent; media.frameRate = 30; media.isStillImage = true
            guard change({ $0.media.append(media) }) else { throw EditFailure.invalidProject }
            return media.id
        } catch { try? FileManager.default.removeItem(at: output); throw error }
    }
}
