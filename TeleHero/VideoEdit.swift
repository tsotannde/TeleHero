import SwiftUI
import AVKit

// The same composition is used for preview and export, including the track's orientation.
enum VideoCrop: String, CaseIterable { case original = "Original", square = "Square", portrait = "9:16", landscape = "16:9"
    var ratio: CGFloat? { switch self { case .original: nil; case .square: 1; case .portrait: 9 / 16; case .landscape: 16 / 9 } }
}
struct CropGeometry {
    let size: CGSize
    let transform: CGAffineTransform
    init(naturalSize: CGSize, preferredTransform: CGAffineTransform, ratio: CGFloat?) {
        let bounds = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform).standardized
        let width = bounds.width, height = bounds.height
        let target = ratio ?? width / height
        let cropWidth = min(width, height * target), cropHeight = min(height, width / target)
        let scale = min(1, 1920 / max(cropWidth, cropHeight))
        size = CGSize(width: max(2, floor(cropWidth * scale / 2) * 2), height: max(2, floor(cropHeight * scale / 2) * 2))
        transform = preferredTransform.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: (size.width - width * scale) / 2, y: (size.height - height * scale) / 2))
    }
}
enum VideoEditFailure: LocalizedError {
    case unavailable
    var errorDescription: String? { "This video couldn't be prepared for editing. Try another take." }
}
@MainActor enum VideoEditEngine {
    static func composition(asset: AVAsset, crop: VideoCrop) async throws -> AVVideoComposition? {
        guard crop != .original else { return nil }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoEditFailure.unavailable }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let duration = try await asset.load(.duration)
        let fps = try await track.load(.nominalFrameRate)
        let geometry = CropGeometry(naturalSize: size, preferredTransform: transform, ratio: crop.ratio)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(geometry.transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration); instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.renderSize = geometry.size
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, min(60, fps.rounded()))))
        composition.instructions = [instruction]
        return composition
    }
    static func export(asset: AVAsset, composition: AVVideoComposition?, start: Double, end: Double, to url: URL) async throws {
        guard start.isFinite, end.isFinite, start >= 0, end > start,
              let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw VideoEditFailure.unavailable }
        exporter.videoComposition = composition
        exporter.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
        do {
            if #available(iOS 18.0, *) { try await exporter.export(to: url, as: .mov) }
            else {
                exporter.outputURL = url; exporter.outputFileType = .mov
                await exporter.export()
                if exporter.status != .completed { throw exporter.error ?? VideoEditFailure.unavailable }
            }
        } catch { try? FileManager.default.removeItem(at: url); throw error }
    }
}

struct VideoEditView: View {
    let take: VideoTake
    @ObservedObject var store: TakeStore
    @Environment(\.dismiss) private var dismiss
    @State private var asset: AVURLAsset?
    @State private var duration = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var crop = VideoCrop.original
    @State private var composition: AVVideoComposition?
    @State private var player = AVPlayer()
    @State private var preparing = true
    @State private var exporting = false
    @State private var message: String?
    @State private var saved = false
    var body: some View {
        NavigationStack {
            GeometryReader { window in
                let wide = window.size.width > 850
                Group {
                    if wide { HStack(spacing: 24) { preview; ScrollView { controls }.frame(width: 330) } }
                    else { VStack(spacing: 16) { preview; ScrollView { controls }.frame(maxHeight: window.size.height * 0.53) } }
                }.padding(20)
            }.background(HeroStyle.paper).navigationTitle("Trim & crop").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(exporting) } }
                .interactiveDismissDisabled(exporting)
                .task { await load() }
                .task(id: crop) { guard let asset else { return }; await preparePreview(asset) }
                .onDisappear { player.pause() }
                .alert(saved ? "Edited copy saved" : "Video editor", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                    Button("OK") { message = nil; if saved { dismiss() } }
                } message: { Text(message ?? "") }
        }.tint(HeroStyle.orange)
    }
    private var preview: some View {
        ZStack { VideoPlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 20)); if preparing { ProgressView("Preparing preview…").padding().background(.regularMaterial, in: Capsule()) } }.frame(maxWidth: .infinity, maxHeight: .infinity).frame(minHeight: 130)
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Keep the good bit.").font(.system(.title2, design: .serif, weight: .semibold))
            Text("Trim the beginning or end, then choose a centered crop. The original stays in My takes.").font(.subheadline).foregroundStyle(.secondary)
            if duration > 0.2 {
                Text("Start · \(start, specifier: "%.1f") s").font(.subheadline.monospacedDigit())
                Slider(value: Binding(get: { start }, set: { start = min($0, end - 0.2); player.pause(); player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }), in: 0...duration).accessibilityLabel("Trim start")
                Text("End · \(end, specifier: "%.1f") s").font(.subheadline.monospacedDigit())
                Slider(value: Binding(get: { end }, set: { end = max($0, start + 0.2); player.pause(); player.seek(to: CMTime(seconds: end, preferredTimescale: 600)) }), in: 0...duration).accessibilityLabel("Trim end")
            }
            Text("Selected · \(max(0, end - start), specifier: "%.1f") seconds").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Picker("Crop", selection: $crop) { ForEach(VideoCrop.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Button { playSelection() } label: { Label("Preview selection", systemImage: "play.fill").frame(maxWidth: .infinity).padding(14) }.buttonStyle(.bordered)
            Button { Task { await save() } } label: { Label(exporting ? "Saving edited copy…" : "Save edited copy", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity).padding(16).background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }
            if exporting { ProgressView(); Text("Keep TeleHero open while the video is saved.").font(.caption).foregroundStyle(.secondary) }
            Text("Editing happens entirely on your device.").font(.caption).foregroundStyle(.secondary)
        }.disabled(preparing || exporting || asset == nil)
    }
    private func load() async {
        let source = AVURLAsset(url: store.url(for: take))
        do {
            let seconds = try await source.load(.duration).seconds
            guard seconds.isFinite, seconds > 0.2 else { throw VideoEditFailure.unavailable }
            duration = seconds; end = seconds; asset = source
            await preparePreview(source)
        } catch { preparing = false; message = error.localizedDescription }
    }
    private func preparePreview(_ source: AVURLAsset) async {
        preparing = true; player.pause()
        do {
            let selectedCrop = crop
            let videoComposition = try await VideoEditEngine.composition(asset: source, crop: selectedCrop)
            guard !Task.isCancelled, crop == selectedCrop else { return }
            composition = videoComposition
            let item = AVPlayerItem(asset: source); item.videoComposition = videoComposition
            player.replaceCurrentItem(with: item); await player.seek(to: CMTime(seconds: start, preferredTimescale: 600))
            preparing = false
        } catch { if !Task.isCancelled { preparing = false; message = error.localizedDescription } }
    }
    private func playSelection() {
        player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }
    private func save() async {
        guard let asset else { return }
        exporting = true; player.pause(); UIApplication.shared.isIdleTimerDisabled = true
        defer { exporting = false; UIApplication.shared.isIdleTimerDisabled = false }
        let output = store.newURL()
        do {
            try await VideoEditEngine.export(asset: asset, composition: composition, start: start, end: end, to: output)
            store.finish(url: output, title: take.title + " · Edited")
            saved = true; message = "Your trimmed and cropped copy is in My takes. Your original is unchanged."
        } catch { message = "Couldn't save the edited copy: \(error.localizedDescription)" }
    }
}
