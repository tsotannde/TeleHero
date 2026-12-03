import Foundation
import AVFoundation
import CoreVideo

@main struct QueueEditingChecks {
    @MainActor static func main() async throws {
        let a = Script(title: "Intro", text: "First line"), b = Script(title: "Body", text: "Second line"), c = Script(title: "Outro", text: "Last line")
        let queue = ScriptQueue(script: a)
        queue.append(b); queue.append(c); queue.append(b); queue.append(Script(title: "Empty", text: "  \n"))
        assert(queue.items.count == 3)
        queue.step(-1); assert(queue.currentID == a.id)
        queue.step(1); assert(queue.currentID == b.id)
        queue.move(b.id, by: 1); assert(queue.index == 2 && queue.currentID == b.id)
        queue.step(1); assert(queue.currentID == b.id)
        queue.remove(b.id); assert(queue.items.count == 3)
        queue.remove(a.id); assert(queue.items.count == 2 && queue.currentID == b.id)
        queue.select(c.id); assert(queue.currentID == c.id)
        queue.remove(b.id); assert(queue.items.count == 1)
        queue.remove(c.id); assert(queue.items.count == 1)
        print("Queue checks passed: ordering, duplicate/empty rejection, bounds, active-script protection.")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TeleHeroEditChecks-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = folder.appendingPathComponent("portrait.mov")
        let writer = try AVAssetWriter(url: raw, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 180, ty: 0)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for frame in 0..<90 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32ARGB, nil, &buffer)
            let pixel = buffer!
            CVPixelBufferLockBaseAddress(pixel, [])
            let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<180 { for x in 0..<320 { let offset = y * stride + x * 4; base[offset] = 255; base[offset+1] = x < 160 ? 230 : 20; base[offset+2] = y < 90 ? 180 : 20; base[offset+3] = 60 } }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            assert(adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished(); await writer.finishWriting(); assert(writer.status == .completed)
        let audioURL = folder.appendingPathComponent("sound.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let samples = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 132300)!
        samples.frameLength = 132300
        for i in 0..<132300 { samples.floatChannelData![0][i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100)) * 0.1 }
        do { let audio = try AVAudioFile(forWriting: audioURL, settings: format.settings); try audio.write(from: samples) }
        let original = AVURLAsset(url: raw), sound = AVURLAsset(url: audioURL)
        let mix = AVMutableComposition()
        let videoSource = try await original.loadTracks(withMediaType: .video)[0]
        let audioSource = try await sound.loadTracks(withMediaType: .audio)[0]
        let length = try await original.load(.duration)
        let video = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try video.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: videoSource, at: .zero)
        video.preferredTransform = try await videoSource.load(.preferredTransform)
        try mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: audioSource, at: .zero)
        for crop in VideoCrop.allCases {
            let composition = try await VideoEditEngine.composition(asset: mix, crop: crop)
            let output = folder.appendingPathComponent("\(crop.rawValue.replacingOccurrences(of: ":", with: "-" )).mov")
            FileHandle.standardError.write(Data("Testing export: \(crop.rawValue)\n".utf8))
            try await VideoEditEngine.export(asset: mix, composition: composition, start: 0.5, end: 2.5, to: output)
            if crop == .original && CommandLine.arguments.contains("--keep-fixture") { let fixture = URL(fileURLWithPath: "/tmp/telehero-edit-fixture.mov"); try? FileManager.default.removeItem(at: fixture); try FileManager.default.copyItem(at: output, to: fixture) }
            let result = AVURLAsset(url: output)
            let duration = try await result.load(.duration).seconds
            assert(abs(duration - 2) < 0.1)
            let tracks = try await result.loadTracks(withMediaType: .video)
            assert(tracks.count == 1)
            let audioTracks = try await result.loadTracks(withMediaType: .audio)
            assert(audioTracks.count == 1, "Keep microphone audio")
            let size = try await tracks[0].load(.naturalSize), transform = try await tracks[0].load(.preferredTransform)
            let bounds = CGRect(origin: .zero, size: size).applying(transform).standardized
            let ratio = bounds.width / bounds.height
            assert(abs(ratio - (crop.ratio ?? 180 / 320)) < 0.025, "Preserve orientation or apply requested crop")
            let image = try await AVAssetImageGenerator(asset: result).image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
            assert(image.width > 0 && image.height > 0)
            print("Export passed: \(crop.rawValue), \(bounds.width) × \(bounds.height), \(duration)s, audio retained, frame decoded.")
        }
        assert(FileManager.default.fileExists(atPath: raw.path), "Original must survive edits")
        print("All queue and editing checks passed.")
    }
}
