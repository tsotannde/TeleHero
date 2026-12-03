import Foundation
import AVFoundation
import CoreVideo
import CoreGraphics
import AudioToolbox

@main struct SequenceEditingChecks {
    @MainActor static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TeleHeroSequenceChecks-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { if !CommandLine.arguments.contains("--keep") { try? FileManager.default.removeItem(at: folder) } }
        let original = folder.appendingPathComponent("original.mov"), blue = folder.appendingPathComponent("blue.mov")
        try await fixture(to: original, portrait: true, audio: true)
        try await fixture(to: blue, portrait: false, audio: false)
        let library = EditLibrary(root: folder.appendingPathComponent("Projects"))
        let document = try library.create(name: "Sequence validation")
        let mediaA = try await document.importVideo(url: original, name: "Portrait red/green", origin: "fixture-A")
        let duplicateMedia = try await document.importVideo(url: original, name: "Again", origin: "fixture-A")
        assert(mediaA == duplicateMedia && document.project.media.count == 1)
        let mediaB = try await document.importVideo(url: blue, name: "Silent landscape blue")
        assert(document.project.media.first { $0.id == mediaA }?.hasAudio == true)
        assert(document.project.media.first { $0.id == mediaB }?.hasAudio == false)
        let a = document.append(mediaID: mediaA, start: 0.2, end: 0.8)!
        let green = document.append(mediaID: mediaA, start: 2.2, end: 3.4)!
        let b = document.append(mediaID: mediaB, start: 0, end: 1)!
        document.updateClip(green) { $0.speed = 2; $0.volume = 0 }
        document.move(b, before: green)
        assert(document.project.clips.map(\.id) == [a, b, green])
        document.moveClips(from: IndexSet([0, 2]), to: 3)
        assert(document.project.clips.map(\.id) == [b, a, green])
        document.undo(); assert(document.project.clips.map(\.id) == [a, b, green])
        document.moveClips(from: IndexSet([99]), to: 0)
        assert(document.project.clips.map(\.id) == [a, b, green])
        assert(abs(document.layout.duration - 2.2) < 0.001)
        let split = document.split(b, at: 0.5)!
        assert(document.project.clips.count == 4 && abs(document.layout.duration - 2.2) < 0.001)
        document.undo(); assert(document.project.clips.count == 3)
        document.redo(); assert(document.project.clips.count == 4)
        document.remove(split); assert(abs(document.layout.duration - 1.7) < 0.001)
        document.undo(); document.undo(); assert(document.project.clips.count == 3)
        let copied = document.duplicate(a)!
        assert(document.project.clips.count == 4 && document.project.media.count == 2)
        document.remove(copied)
        let snapshot = document.project
        document.updateClip(a) { $0.start = -5 }
        assert(document.project == snapshot && document.error != nil, "Reject invalid mutation without changing or losing draft")
        document.error = nil
        document.change { $0.resolution = .hd720; $0.canvas = .landscape }
        try FileManager.default.removeItem(at: original)
        assert(FileManager.default.fileExists(atPath: document.mediaURL(document.project.media[0]).path), "Project owns safe source copy")
        let restoredLibrary = EditLibrary(root: library.root)
        assert(restoredLibrary.projects.count == 1)
        let restored = restoredLibrary.open(restoredLibrary.projects[0]); assert(restored.project.clips == document.project.clips)
        FileHandle.standardError.write(Data("Model/persistence/undo/range checks passed. Exporting cuts…\n".utf8))
        do { _ = try await SequenceEngine.build(document.project, directory: document.directory, shouldCancel: { true }); fatalError("Cancellation ignored") } catch is CancellationError { }
        let cutOutput = folder.appendingPathComponent("cuts.mov")
        try await render(document, to: cutOutput)
        let cutAsset = AVURLAsset(url: cutOutput)
        let cutDuration = try await cutAsset.load(.duration).seconds
        assert(abs(cutDuration - 2.2) < 0.08)
        let redColor = try await color(cutAsset, at: 0.25), blueColor = try await color(cutAsset, at: 1.0), greenColor = try await color(cutAsset, at: 1.95)
        assert(redColor.0 > redColor.1 * 1.5 && redColor.0 > redColor.2 * 1.5, "First range is red")
        assert(blueColor.2 > blueColor.0 * 1.5 && blueColor.2 > blueColor.1 * 1.5, "Reordered silent source is blue")
        assert(greenColor.1 > greenColor.0 * 1.5 && greenColor.1 > greenColor.2 * 1.5, "Second range of same source is green")
        let loud = try await rms(cutAsset, start: 0.1, duration: 0.25), silent = try await rms(cutAsset, start: 1.85, duration: 0.25)
        assert(loud > 0.01 && silent < 0.002, "Audio and per-clip mute survive render")
        document.updateClip(a) { $0.transition = .dissolve }
        document.updateClip(b) { $0.transition = .dissolve; $0.framing = .fill; $0.zoom = 1.4; $0.offsetX = 0.5 }
        assert(abs(document.layout.duration - 1.6) < 0.001)
        let dissolveOutput = folder.appendingPathComponent("dissolve.mov")
        try await render(document, to: dissolveOutput)
        let dissolveAsset = AVURLAsset(url: dissolveOutput)
        let blended = try await color(dissolveAsset, at: 0.45)
        FileHandle.standardError.write(Data("Blend RGB: \(blended)\n".utf8))
        assert(blended.0 > 0.15 && blended.2 > 0.15, "Transition blends both images, no black gap")
        let audioFile = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { $0.pathExtension == "wav" }!
        try await document.importAudio(url: audioFile)
        document.change { $0.music?.offset = 0.75; $0.music?.volume = 0.5; $0.music?.fade = 0.2 }
        let musicOutput = folder.appendingPathComponent("music.mov")
        try await render(document, to: musicOutput)
        let musicAsset = AVURLAsset(url: musicOutput)
        let musicMiddle = try await rms(musicAsset, start: 1.32, duration: 0.06), musicFade = try await rms(musicAsset, start: 1.56, duration: 0.025)
        assert(musicMiddle > 0.015 && musicFade < musicMiddle * 0.5, "Soundtrack renders under muted footage with a fade out")
        document.undo(); document.undo(); assert(document.project.music == nil)
        for canvas in EditCanvas.allCases {
            document.change { $0.canvas = canvas }
            let result = try await SequenceEngine.build(document.project, directory: document.directory)
            assert(abs(result.video.renderSize.width / result.video.renderSize.height - (canvas.ratio ?? 180.0 / 320)) < 0.01)
        }
        document.change { $0.canvas = .square; $0.resolution = .uhd4K; $0.frameRate = 60 }
        let fourK = try await SequenceEngine.build(document.project, directory: document.directory)
        assert(fourK.video.renderSize == CGSize(width: 3840, height: 3840) && fourK.video.frameDuration.timescale == 60)
        let invalid = folder.appendingPathComponent("not-a-folder"); try Data().write(to: invalid)
        let failed = EditDocument(project: EditProject(), directory: invalid)
        let before = failed.project; assert(!failed.change { $0.name = "Must not lose data" }); assert(failed.project == before && !failed.canUndo)
        try Data("corrupt".utf8).write(to: document.directory.appendingPathComponent("project.json"))
        let recovered = EditLibrary(root: library.root); assert(recovered.projects.count == 1 && recovered.error != nil)
        let missing = restored.mediaURL(restored.project.media[0]); try FileManager.default.removeItem(at: missing)
        do { _ = try await SequenceEngine.build(restored.project, directory: restored.directory); fatalError("Missing media accepted") } catch { }
        print("PASS: repeated source ranges, reorder, split, duplicate/delete, undo/redo, safe local media copies, atomic persistence/recovery, invalid-edit rollback, mixed orientation, silent video, speed, mute, audio, frame colors, dissolves, canvas/resolution/fps, missing-media rejection.")
        print("Cut duration: \(cutDuration)s. Dissolve duration: \(try await dissolveAsset.load(.duration).seconds)s.")
        if CommandLine.arguments.contains("--keep") { print("Fixtures retained at \(folder.path)") }
    }
    @MainActor static func render(_ document: EditDocument, to url: URL) async throws {
        let result = try await SequenceEngine.build(document.project, directory: document.directory)
        let exporter = AVAssetExportSession(asset: result.asset, presetName: AVAssetExportPresetHighestQuality)!
        exporter.videoComposition = result.video; exporter.audioMix = result.audio
        exporter.timeRange = CMTimeRange(start: .zero, duration: SequenceEngine.time(result.layout.duration))
        try await exporter.export(to: url, as: .mov)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        assert(abs(duration - result.layout.duration) < 0.08)
    }
    static func color(_ asset: AVAsset, at time: Double) async throws -> (Double, Double, Double) {
        let generator = AVAssetImageGenerator(asset: asset); generator.appliesPreferredTrackTransform = true; generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let center = image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1))!
        context.draw(center, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }
    static func rms(_ asset: AVAsset, start: Double, duration: Double) async throws -> Double {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return 0 }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: duration, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
        reader.add(output); reader.startReading(); var sum = 0.0, count = 0
        while let sample = output.copyNextSampleBuffer(), let buffer = CMSampleBufferGetDataBuffer(sample) {
            let length = CMBlockBufferGetDataLength(buffer); var values = [Float](repeating: 0, count: length / 4)
            values.withUnsafeMutableBytes { bytes in _ = CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: length, destination: bytes.baseAddress!) }
            for value in values { sum += Double(value * value); count += 1 }
        }
        return count > 0 ? sqrt(sum / Double(count)) : 0
    }
    static func fixture(to url: URL, portrait: Bool, audio: Bool) async throws {
        let raw = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mov")
        let writer = try AVAssetWriter(url: raw, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        if portrait { input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 180, ty: 0) }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for frame in 0..<120 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?; CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32ARGB, nil, &buffer)
            let pixel = buffer!; CVPixelBufferLockBaseAddress(pixel, [])
            let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<180 { for x in 0..<320 { let i = y * stride + x * 4; bytes[i] = 255; bytes[i+1] = portrait && frame < 60 ? 240 : 10; bytes[i+2] = portrait && frame >= 60 ? 240 : 10; bytes[i+3] = portrait ? 10 : 240 } }
            CVPixelBufferUnlockBaseAddress(pixel, []); assert(adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished(); await writer.finishWriting(); assert(writer.status == .completed)
        guard audio else { try FileManager.default.moveItem(at: raw, to: url); return }
        let soundURL = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, buffer = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, frameCapacity: 176400)!
        buffer.frameLength = 176400
        for i in 0..<176400 { buffer.floatChannelData![0][i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100)) * 0.15 }
        do { let file = try AVAudioFile(forWriting: soundURL, settings: format.settings); try file.write(from: buffer) }
        let video = AVURLAsset(url: raw), sound = AVURLAsset(url: soundURL), composition = AVMutableComposition()
        let v = try await video.loadTracks(withMediaType: .video)[0], a = try await sound.loadTracks(withMediaType: .audio)[0], length = try await video.load(.duration)
        let vt = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try vt.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: v, at: .zero); vt.preferredTransform = try await v.load(.preferredTransform)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: a, at: .zero)
        let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)!; try await export.export(to: url, as: .mov)
    }
}
