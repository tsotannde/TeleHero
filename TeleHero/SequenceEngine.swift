import Foundation
import AVFoundation
import CoreGraphics

struct SequenceBuild {
    let asset: AVMutableComposition
    let video: AVMutableVideoComposition
    let audio: AVMutableAudioMix
    let layout: EditLayout
    func playerItem() -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset.copy() as! AVComposition)
        item.videoComposition = video.copy() as? AVVideoComposition; item.audioMix = audio.copy() as? AVAudioMix; item.audioTimePitchAlgorithm = .timeDomain
        item.seekingWaitsForVideoCompositionRendering = true
        return item
    }
}
struct SequenceTransform {
    let value: CGAffineTransform
    init(natural: CGSize, preferred: CGAffineTransform, canvas: CGSize, clip: EditClip) {
        let bounds = CGRect(origin: .zero, size: natural).applying(preferred).standardized
        let sx = canvas.width / bounds.width, sy = canvas.height / bounds.height
        let scale = (clip.framing == .fit ? min(sx, sy) : max(sx, sy)) * clip.zoom
        let width = bounds.width * scale, height = bounds.height * scale
        let x = (canvas.width - width) / 2 - clip.offsetX * max(width, canvas.width) / 2
        let y = (canvas.height - height) / 2 - clip.offsetY * max(height, canvas.height) / 2
        value = preferred.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale)).concatenating(CGAffineTransform(translationX: x, y: y))
    }
}
@MainActor enum SequenceEngine {
    static func time(_ value: Double) -> CMTime { CMTime(seconds: value, preferredTimescale: 60000) }
    static func build(_ project: EditProject, directory: URL, shouldCancel: () -> Bool = { false }) async throws -> SequenceBuild {
        _ = try project.validated()
        guard !project.clips.isEmpty else { throw EditFailure.emptySequence }
        let layout = EditLayout(project: project), composition = AVMutableComposition()
        let videoTracks = (0..<2).compactMap { _ in composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) }
        let audioTracks = (0..<2).compactMap { _ in composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
        guard videoTracks.count == 2, audioTracks.count == 2, let first = project.source(project.clips[0]) else { throw EditFailure.unsupportedMedia }
        let ratio = project.canvas.ratio ?? first.width / first.height
        let edge = project.resolution.longEdge
        let render = CGSize(width: floor((ratio >= 1 ? edge : edge * ratio) / 2) * 2, height: floor((ratio >= 1 ? edge / ratio : edge) / 2) * 2)
        var assets: [UUID: AVURLAsset] = [:], transforms: [UUID: CGAffineTransform] = [:]
        var audibleTracks = Set<Int>()
        let audioParameters = audioTracks.map { AVMutableAudioMixInputParameters(track: $0) }
        for (index, placement) in layout.placements.enumerated() {
            try Task.checkCancellation(); if shouldCancel() { throw CancellationError() }
            let clip = placement.clip
            guard let media = project.source(clip) else { throw EditFailure.invalidProject }
            let url = directory.appendingPathComponent("Media", isDirectory: true).appendingPathComponent(media.filename)
            guard FileManager.default.fileExists(atPath: url.path) else { throw EditFailure.missingMedia(media.name) }
            let source = assets[media.id] ?? AVURLAsset(url: url); assets[media.id] = source
            guard let video = try await source.loadTracks(withMediaType: .video).first else { throw EditFailure.unsupportedMedia }
            let sourceRange = CMTimeRange(start: time(clip.start), end: time(clip.end))
            let actual = try await source.load(.duration).seconds
            guard clip.end <= actual + 0.005 else { throw EditFailure.invalidProject }
            let destination = videoTracks[index % 2]
            try destination.insertTimeRange(sourceRange, of: video, at: time(placement.start))
            destination.scaleTimeRange(CMTimeRange(start: time(placement.start), duration: sourceRange.duration), toDuration: time(clip.duration))
            let natural = try await video.load(.naturalSize), preferred = try await video.load(.preferredTransform)
            transforms[clip.id] = SequenceTransform(natural: natural, preferred: preferred, canvas: render, clip: clip).value
            if let audio = try await source.loadTracks(withMediaType: .audio).first {
                let audioRange = try await audio.load(.timeRange)
                let intersection = CMTimeRangeGetIntersection(sourceRange, otherRange: audioRange)
                if intersection.isValid && intersection.duration.seconds > 0 {
                    audibleTracks.insert(index % 2)
                    let at = placement.start + (intersection.start.seconds - clip.start) / clip.speed
                    try audioTracks[index % 2].insertTimeRange(intersection, of: audio, at: time(at))
                    audioTracks[index % 2].scaleTimeRange(CMTimeRange(start: time(at), duration: intersection.duration), toDuration: time(intersection.duration.seconds / clip.speed))
                }
            }
            let parameters = audioParameters[index % 2], volume = Float(clip.volume)
            parameters.setVolume(volume, at: time(placement.start))
            if placement.incoming > 0 { parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: time(placement.start), duration: time(placement.incoming))) }
            if placement.outgoing > 0 { parameters.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: time(placement.end - placement.outgoing), duration: time(placement.outgoing))) }
            parameters.setVolume(0, at: time(placement.end))
        }
        var boundaries = Set<Double>([0, layout.duration])
        for placement in layout.placements { boundaries.insert(placement.start); boundaries.insert(placement.end) }
        let sorted = boundaries.sorted()
        var instructions: [AVVideoCompositionInstructionProtocol] = []
        for (start, end) in zip(sorted, sorted.dropFirst()) where end - start > 0.000001 {
            let middle = (start + end) / 2
            let active = layout.placements.enumerated().filter { middle >= $0.element.start && middle < $0.element.end }
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: time(start), end: time(end))
            instruction.backgroundColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            var layers: [AVMutableVideoCompositionLayerInstruction] = []
            // Outgoing is on top; fading it reveals the incoming clip beneath it.
            for (index, placement) in active {
                let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTracks[index % 2])
                layer.setTransform(transforms[placement.clip.id]!, at: time(start))
                if active.count > 1, placement.clip.id == active.first?.element.clip.id, placement.outgoing > 0 {
                    let overlapStart = placement.end - placement.outgoing
                    let from = Float(max(0, min(1, (placement.end - start) / placement.outgoing)))
                    let to = Float(max(0, min(1, (placement.end - end) / placement.outgoing)))
                    layer.setOpacityRamp(fromStartOpacity: from, toEndOpacity: to, timeRange: CMTimeRange(start: time(max(start, overlapStart)), end: time(end)))
                } else { layer.setOpacity(1, at: time(start)) }
                layers.append(layer)
            }
            instruction.layerInstructions = layers
            instructions.append(instruction)
        }
        let video = AVMutableVideoComposition()
        video.instructions = instructions; video.renderSize = render
        video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(project.frameRate))
        video.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        video.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        video.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let audio = AVMutableAudioMix()
        var allAudio: [AVAudioMixInputParameters] = audioParameters.enumerated().filter { audibleTracks.contains($0.offset) }.map { $0.element }
        for (index, track) in audioTracks.enumerated() where !audibleTracks.contains(index) { composition.removeTrack(track) }
        if project.clips.count == 1 { composition.removeTrack(videoTracks[1]) }
        if let music = project.music, music.offset < layout.duration {
            let url = directory.appendingPathComponent("Media").appendingPathComponent(music.filename)
            guard FileManager.default.fileExists(atPath: url.path) else { throw EditFailure.missingMedia(music.name) }
            let asset = AVURLAsset(url: url)
            guard let source = try await asset.loadTracks(withMediaType: .audio).first,
                  let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw EditFailure.unsupportedMedia }
            let length = min(music.end - music.start, layout.duration - music.offset)
            let range = CMTimeRange(start: time(music.start), duration: time(length))
            try track.insertTimeRange(range, of: source, at: time(music.offset))
            let parameters = AVMutableAudioMixInputParameters(track: track)
            let gain = Float(music.volume), fade = min(music.fade, length / 2)
            parameters.setVolume(gain, at: time(music.offset))
            if fade > 0 {
                parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: gain, timeRange: CMTimeRange(start: time(music.offset), duration: time(fade)))
                parameters.setVolumeRamp(fromStartVolume: gain, toEndVolume: 0, timeRange: CMTimeRange(start: time(music.offset + length - fade), duration: time(fade)))
            }
            allAudio.append(parameters)
        }
        audio.inputParameters = allAudio
        return SequenceBuild(asset: composition, video: video, audio: audio, layout: layout)
    }
    static func inspect(_ url: URL, name: String, origin: String? = nil) async throws -> EditMedia {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw EditFailure.unsupportedMedia }
        let duration = try await asset.load(.duration).seconds
        let natural = try await track.load(.naturalSize), transform = try await track.load(.preferredTransform)
        let fps = try await track.load(.nominalFrameRate)
        let display = CGRect(origin: .zero, size: natural).applying(transform).standardized
        guard duration.isFinite, duration > 0.05, display.width > 0, display.height > 0 else { throw EditFailure.unsupportedMedia }
        let hasAudio = (try? await asset.loadTracks(withMediaType: .audio))?.isEmpty == false
        return EditMedia(id: UUID(), filename: UUID().uuidString + "." + (url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()), name: String(name.prefix(200)), duration: duration, width: display.width, height: display.height, frameRate: max(1, Double(fps)), origin: origin, hasAudio: hasAudio)
    }
}
extension EditDocument {
    func importVideo(url: URL, name: String, origin: String? = nil) async throws -> UUID {
        if let origin, let existing = project.media.first(where: { $0.origin == origin }), FileManager.default.fileExists(atPath: mediaURL(existing).path) { return existing.id }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let media = try await SequenceEngine.inspect(url, name: name, origin: origin)
        let mediaFolder = directory.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        let output = mediaURL(media)
        do {
            try await Task.detached(priority: .userInitiated) { try FileManager.default.copyItem(at: url, to: output) }.value
            guard change({ $0.media.append(media) }) else { throw EditFailure.invalidProject }
            return media.id
        } catch { try? FileManager.default.removeItem(at: output); throw error }
    }
}

extension EditDocument {
    func importAudio(url: URL) async throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        guard !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else { throw EditFailure.unsupportedAudio }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration >= 0.01 else { throw EditFailure.unsupportedAudio }
        let filename = UUID().uuidString + "." + url.pathExtension
        let folder = directory.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(filename)
        do {
            try await Task.detached(priority: .userInitiated) { try FileManager.default.copyItem(at: url, to: destination) }.value
            let music = EditMusic(filename: filename, name: String(url.deletingPathExtension().lastPathComponent.prefix(200)), sourceDuration: duration, end: duration)
            guard change({ $0.music = music }) else { throw EditFailure.invalidProject }
        } catch { try? FileManager.default.removeItem(at: destination); throw error }
    }
}
