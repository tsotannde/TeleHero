import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main struct EditorAuditChecks {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("TeleHeroAudit-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { if !CommandLine.arguments.contains("--keep") { try? FileManager.default.removeItem(at: root) } }
        let png = root.appendingPathComponent("Magenta.png"), jpeg = root.appendingPathComponent("Portrait-EXIF.jpg")
        try image(to: png, jpeg: false); try image(to: jpeg, jpeg: true)
        assert(PhotoClipEngine.isImage(png) && PhotoClipEngine.isImage(jpeg))
        let library = EditLibrary(root: root.appendingPathComponent("Projects"))
        let document = try library.create(name: "Photo and video audit")
        let a = try await document.importImage(url: png, name: "Magenta PNG")
        let b = try await document.importImage(url: jpeg, name: "Rotated JPEG")
        let photo = document.project.media.first { $0.id == a }!, portrait = document.project.media.first { $0.id == b }!
        assert(photo.isStillImage == true && abs(photo.duration - 30) < 0.05)
        assert(portrait.width == 80 && portrait.height == 120, "EXIF rotation is applied before encoding")
        let moving = try await document.importVideo(url: document.mediaURL(photo), name: "MOV source")
        assert(document.project.media.first { $0.id == moving }?.isStillImage != true)
        let clipA = document.append(mediaID: a, start: 0, end: 5)!, clipB = document.append(mediaID: moving, start: 0, end: 2)!
        document.move(clipA, relativeTo: clipB, after: true)
        assert(document.project.clips.map(\.id) == [clipB, clipA], "Drag insertion can reach the end")
        document.undo(); assert(document.project.clips.map(\.id) == [clipA, clipB])
        let session = SequenceSession(document: document)
        session.openSource(b); assert(session.selectedClip == nil && session.rangeEnd == 5)
        let unchanged = document.project; session.applyTrim(); assert(document.project == unchanged, "A different source cannot trim the old clip")
        session.selectClip(clipA); session.seek(2); session.markRange(isStart: true)
        assert(session.sourceMode && session.selectedClip == clipA && abs(session.rangeStart - 2) < 0.01)
        session.applyTrim(); assert(document.project.clips[0].start == 2)
        session.seek(4); session.markRange(isStart: false); session.applyTrim()
        assert(document.project.clips[0].end == 4 && document.project.clips[0].duration == 2)
        let beforeImport = document.project.clips.count
        await session.importFile(jpeg, name: "Photo from Files")
        assert(session.message == nil && document.project.clips.count == beforeImport + 1)
        assert(!session.sourceMode && session.clip?.duration == 5, "Import adds a visible 5-second image to the timeline")
        let importedStart = document.layout.placements.last!.start
        await session.rebuild()
        assert(abs(session.playhead - importedStart) < 0.05, "Preview rebuild preserves the selected clip position")
        assert(!session.canSplit, "Split is unavailable at a clip boundary")
        session.seek(importedStart + 0.5); assert(session.canSplit)
        let priorCount = document.project.clips.count
        session.appendFullSource(a)
        assert(!session.sourceMode && document.project.clips.count == priorCount + 1 && session.clip?.duration == 5)
        document.undo(); session.refreshSelection()
        session.selectClip(document.project.clips.last!.id)
        await session.rebuild()
        let copy = document.project.media.last!; assert(copy.isStillImage == true)
        try FileManager.default.removeItem(at: jpeg)
        assert(FileManager.default.fileExists(atPath: document.mediaURL(copy).path))
        let reopened = library.open(document.project)
        assert(reopened.project.media.last?.isStillImage == true)
        let t0 = SequenceTransform(natural: CGSize(width: 320, height: 180), preferred: .identity, canvas: CGSize(width: 1280, height: 720), clip: EditClip(mediaID: a, start: 0, end: 1)).value
        var pan = EditClip(mediaID: a, start: 0, end: 1); pan.offsetX = 0.5
        let t1 = SequenceTransform(natural: CGSize(width: 320, height: 180), preferred: .identity, canvas: CGSize(width: 1280, height: 720), clip: pan).value
        assert(abs(t1.tx - t0.tx) > 100, "Pan works without requiring zoom first")
        document.change { $0.resolution = .hd720; $0.canvas = .landscape }
        let takes = TakeStore(directory: root.appendingPathComponent("Takes"))
        await session.export(takes: takes)
        assert(session.exportedURL != nil && takes.takes.count == 1, session.message ?? "Export missing")
        let output = AVURLAsset(url: session.exportedURL!)
        let outputDuration = try await output.load(.duration).seconds
        assert(abs(outputDuration - 9) < 0.08)
        let first = try await color(output, at: 0.5), last = try await color(output, at: 8)
        assert(first.0 > 0.7 && first.2 > 0.7, "Photo survives mixed sequence export")
        assert(last.0 > 0.7 && last.1 < 0.2 && last.2 < 0.2, "Oriented photo survives source deletion and export")
        session.stop()
        let cancelledSession = SequenceSession(document: document)
        let cancelledTakes = TakeStore(directory: root.appendingPathComponent("Cancelled takes"))
        let beforeCancel = document.project
        let cancelTask = Task { @MainActor in await Task.yield(); cancelledSession.cancelExport() }
        await cancelledSession.export(takes: cancelledTakes); await cancelTask.value
        assert(cancelledSession.exportedURL == nil && cancelledTakes.takes.isEmpty && document.project == beforeCancel, "Cancelled export must not publish a partial take or alter the draft")
        assert(cancelledSession.message?.contains("cancelled") == true)
        let partials = try FileManager.default.contentsOfDirectory(at: document.directory.appendingPathComponent("Render"), includingPropertiesForKeys: nil)
        assert(partials.isEmpty, "Cancelled render files are removed")
        cancelledSession.stop()
        let empty = try library.create(name: "Undo import")
        let only = try await empty.importImage(url: png, name: "Undo this")
        let emptySession = SequenceSession(document: empty); assert(emptySession.rangeEnd == 5); emptySession.openSource(only)
        empty.undo(); emptySession.refreshSelection(); await emptySession.rebuild()
        assert(emptySession.media == nil && emptySession.selectedClip == nil && !emptySession.sourceMode && !emptySession.building)
        emptySession.stop()
        let broken = root.appendingPathComponent("broken.jpg"); try Data("not an image".utf8).write(to: broken)
        let snapshot = document.project
        do { _ = try await document.importImage(url: broken, name: "Bad image"); fatalError("Corrupt image accepted") } catch { assert(document.project == snapshot) }
        print("PASS: PNG/JPEG import, EXIF orientation, photo duration, mixed photo/MOV export, preserved source copies, imported-photo timeline insertion, correct source selection, In/Out marking, trim, undo import, empty preview reset, drag-to-end ordering, pan without zoom, export cancellation/partial cleanup, and corrupt-image rollback.")
        if CommandLine.arguments.contains("--keep") { print("Fixtures: " + root.path) }
    }
    static func image(to url: URL, jpeg: Bool) throws {
        let context = CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: jpeg ? 0 : 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, (jpeg ? UTType.jpeg.identifier : UTType.png.identifier) as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, (jpeg ? [kCGImagePropertyOrientation: 6] : [:]) as CFDictionary)
        assert(CGImageDestinationFinalize(destination))
    }
    static func color(_ asset: AVAsset, at time: Double) async throws -> (Double, Double, Double) {
        let generator = AVAssetImageGenerator(asset: asset); generator.appliesPreferredTrackTransform = true
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }
}
