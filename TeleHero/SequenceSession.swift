import SwiftUI
import AVFoundation
import Combine
#if canImport(UIKit)
import UIKit
#endif

@MainActor final class SequenceSession: ObservableObject {
    let document: EditDocument
    let player = AVPlayer()
    @Published var selectedClip: UUID?
    @Published var selectedMedia: UUID?
    @Published var sourceMode = false
    @Published var rangeStart = 0.0
    @Published var rangeEnd = 0.0
    @Published var playhead = 0.0
    @Published var playing = false
    @Published var building = false
    @Published var importing = false
    @Published var exporting = false
    @Published var exportProgress = 0.0
    @Published var cancellingExport = false
    @Published var message: String?
    @Published var exportedURL: URL?
    @Published private(set) var renderedPreview = false
    private var previewFailureObserver: NSObjectProtocol?
    private var previewExporter: AVAssetExportSession?
    private var previewURL: URL?
    private var useRenderedPreview = false
    private var rateObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var observer: Any?
    private var buildTask: Task<Void, Never>?
    private var exporter: AVAssetExportSession?
    private var build: SequenceBuild?
    private var buildRevision = -1
    private var previewGeneration = 0
    private var seekGeneration = 0
    init(document: EditDocument) {
        self.document = document
        player.automaticallyWaitsToMinimizeStalling = false
        if let first = document.project.clips.first { selectedClip = first.id; selectedMedia = first.mediaID; rangeStart = first.start; rangeEnd = first.end }
        else if let first = document.project.media.first { selectedMedia = first.id; rangeEnd = first.isStillImage == true ? min(5, first.duration) : first.duration; sourceMode = true }
        rateObservation = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in self?.playing = player.rate > 0 }
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard !self.building else { return }
                let current = self.player.currentTime().seconds
                if current.isFinite { self.playhead = current }
                self.playing = self.player.rate > 0
            }
        }
    }
    var media: EditMedia? { document.project.media.first { $0.id == selectedMedia } }
    var clip: EditClip? { document.project.clips.first { $0.id == selectedClip } }
    var duration: Double { sourceMode ? (media?.duration ?? 0) : document.layout.duration }
    private func replaceItem(_ item: AVPlayerItem) {
        if let previewFailureObserver { NotificationCenter.default.removeObserver(previewFailureObserver) }
        previewFailureObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === item else { return }
                if self.building && self.useRenderedPreview { return }
                self.pause()
                if !self.sourceMode && !self.useRenderedPreview {
                    self.useRenderedPreview = true
                    self.scheduleBuild()
                } else { self.message = "Preview playback failed. Your project is saved. Try reopening the source video or exporting the sequence." }
            }
        }
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                if let self, self.player.currentItem === item, item.status == .failed { self.building = false; self.message = "Preview couldn't load: " + (item.error?.localizedDescription ?? "Unsupported video") }
            }
        }
        player.replaceCurrentItem(with: item)
    }
    func scheduleBuild() {
        pause(); buildTask?.cancel(); previewExporter?.cancelExport(); previewGeneration += 1
        building = !sourceMode && !document.project.clips.isEmpty
        buildTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)); try Task.checkCancellation(); await self?.rebuild() } catch { }
        }
    }
    func rebuild() async {
        guard !sourceMode else { return }
        previewGeneration += 1; let generation = previewGeneration
        guard !document.project.clips.isEmpty else { player.replaceCurrentItem(with: nil); build = nil; buildRevision = document.revision; playhead = 0; building = false; renderedPreview = false; return }
        building = true
        let revision = document.revision, project = document.project, targetTime = playhead
        do {
            let result = try await SequenceEngine.build(project, directory: document.directory)
            guard !Task.isCancelled, generation == previewGeneration, revision == document.revision, !sourceMode else { return }
            build = result; buildRevision = revision
            if useRenderedPreview {
                let item = try await renderPreview(project: project, revision: revision, generation: generation)
                try Task.checkCancellation()
                guard generation == previewGeneration, revision == document.revision, !sourceMode else { return }
                replaceItem(item); renderedPreview = true
            } else { replaceItem(result.playerItem()); renderedPreview = false }
            await seekAsync(min(targetTime, max(0, result.layout.duration - 0.001)))
            if !Task.isCancelled && generation == previewGeneration { building = false }
        } catch { if !Task.isCancelled && generation == previewGeneration { building = false; message = error.localizedDescription } }
    }
    private func renderPreview(project: EditProject, revision: Int, generation: Int) async throws -> AVPlayerItem {
        // Some devices/runtime versions reject live composition playback despite supporting export.
        // Render a local 720p proxy only after that failure; the editable project remains the source of truth.
        var proxyProject = project; proxyProject.resolution = .hd720
        let result = try await SequenceEngine.build(proxyProject, directory: document.directory)
        try Task.checkCancellation()
        guard let session = AVAssetExportSession(asset: result.asset, presetName: AVAssetExportPresetHighestQuality) else { throw EditFailure.unsupportedMedia }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("TeleHero-preview-" + UUID().uuidString + ".mov")
        session.videoComposition = result.video; session.audioMix = result.audio; session.audioTimePitchAlgorithm = .timeDomain
        previewExporter = session
        do {
            if #available(iOS 18.0, *) { try await session.export(to: output, as: .mov) }
            else { session.outputURL = output; session.outputFileType = .mov; await session.export(); if session.status != .completed { throw session.error ?? CancellationError() } }
            try Task.checkCancellation()
            guard generation == previewGeneration, revision == document.revision, !sourceMode else { throw CancellationError() }
            let old = previewURL; previewURL = output
            if let old { try? FileManager.default.removeItem(at: old) }
            previewExporter = nil
            return AVPlayerItem(url: output)
        } catch { try? FileManager.default.removeItem(at: output); throw error }
    }
    func useSequence() {
        pause(); sourceMode = false; playhead = 0; building = false; scheduleBuild()
    }
    func openSource(_ id: UUID) {
        guard let media = document.project.media.first(where: { $0.id == id }) else { return }
        pause(); buildTask?.cancel(); previewExporter?.cancelExport(); previewGeneration += 1; building = false; renderedPreview = false; selectedMedia = id; sourceMode = true
        selectedClip = nil
        rangeStart = 0; rangeEnd = media.isStillImage == true ? min(5, media.duration) : media.duration
        replaceItem(AVPlayerItem(url: document.mediaURL(media))); playhead = 0
    }
    func showSelectedSource() {
        guard let selectedMedia, let media else { return }
        let start = rangeStart, end = rangeEnd, editingClip = selectedClip
        openSource(selectedMedia); selectedClip = editingClip; rangeStart = max(0, start); rangeEnd = min(media.duration, end); seek(rangeStart)
    }
    func selectClip(_ id: UUID, seekTo time: Double? = nil) {
        guard let clip = document.project.clips.first(where: { $0.id == id }) else { return }
        pause(); selectedClip = id; selectedMedia = clip.mediaID; rangeStart = clip.start; rangeEnd = clip.end
        if sourceMode || buildRevision != document.revision { sourceMode = false; playhead = time ?? document.layout.placements.first(where: { $0.clip.id == id })?.start ?? 0; scheduleBuild() }
        else { seek(time ?? document.layout.placements.first(where: { $0.clip.id == id })?.start ?? 0) }
    }
    func pause() { seekGeneration += 1; player.pause(); playing = false }
    func seek(_ time: Double) {
        let bounded = min(max(0, time), max(0, duration))
        playhead = bounded
        player.seek(to: SequenceEngine.time(bounded), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    private func seekAsync(_ time: Double) async { playhead = time; await player.seek(to: SequenceEngine.time(time), toleranceBefore: .zero, toleranceAfter: .zero) }
    func togglePlay() {
        guard player.currentItem != nil, !building else { return }
        if player.rate > 0 { pause(); return }
        let end = sourceMode ? rangeEnd : duration
        player.currentItem?.forwardPlaybackEndTime = SequenceEngine.time(end)
        if playhead >= end - 0.03 || (sourceMode && playhead < rangeStart) {
            seekGeneration += 1; let generation = seekGeneration
            player.seek(to: SequenceEngine.time(sourceMode ? rangeStart : 0), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor [weak self] in guard let self, finished, self.seekGeneration == generation else { return }; self.player.play(); self.playing = true }
            }
        } else { player.play(); playing = true }
    }
    func setRange(start: Double? = nil, end: Double? = nil) {
        guard let media else { return }
        pause()
        if let start { rangeStart = max(0, min(rangeEnd - media.frame, (start / media.frame).rounded() * media.frame)) }
        if let end { rangeEnd = min(media.duration, max(rangeStart + media.frame, (end / media.frame).rounded() * media.frame)) }
        if sourceMode { seek(start != nil ? rangeStart : max(rangeStart, rangeEnd - media.frame)) }
    }
    func markRange(isStart: Bool) {
        if !sourceMode {
            guard let clip, let placement = document.layout.placements.first(where: { $0.clip.id == clip.id }) else { return }
            let position = clip.start + max(0, min(clip.duration, playhead - placement.start)) * clip.speed
            showSelectedSource()
            setRange(start: isStart ? position : nil, end: isStart ? nil : position)
        } else { setRange(start: isStart ? playhead : nil, end: isStart ? nil : playhead) }
    }
    var canSplit: Bool {
        guard !sourceMode, !building, let placement = document.layout.placement(at: playhead), let source = document.project.source(placement.clip) else { return false }
        let point = ((placement.clip.start + (playhead - placement.start) * placement.clip.speed) / source.frame).rounded() * source.frame
        return point - placement.clip.start >= source.frame * 0.9 && placement.clip.end - point >= source.frame * 0.9
    }
    func appendFullSource(_ id: UUID) {
        guard let source = document.project.media.first(where: { $0.id == id }) else { return }
        pause()
        if let next = document.append(mediaID: id, start: 0, end: source.isStillImage == true ? min(5, source.duration) : source.duration) { selectClip(next) }
    }
    func addSelection() {
        guard let selectedMedia else { return }
        if let id = document.append(mediaID: selectedMedia, start: rangeStart, end: rangeEnd) { selectClip(id) }
    }
    func applyTrim() {
        guard let selectedClip else { return }
        let start = rangeStart, end = rangeEnd
        document.updateClip(selectedClip) { $0.start = start; $0.end = end }
        if !sourceMode { scheduleBuild() }
    }
    func split() {
        guard !sourceMode, let placement = document.layout.placement(at: playhead) else { return }
        let sourceTime = placement.clip.start + (playhead - placement.start) * placement.clip.speed
        if let right = document.split(placement.clip.id, at: sourceTime) { selectedClip = right; refreshSelection(); scheduleBuild() }
        else { message = "Place the playhead inside a clip, at least one source frame from either edge." }
    }
    func refreshSelection() {
        if sourceMode {
            if media == nil {
                if let first = document.project.media.first { openSource(first.id) }
                else { pause(); sourceMode = false; selectedMedia = nil; selectedClip = nil; playhead = 0 }
            } else if !document.project.clips.contains(where: { $0.id == selectedClip }) { selectedClip = nil }
            return
        }
        if let clip { selectedMedia = clip.mediaID; rangeStart = clip.start; rangeEnd = clip.end }
        else if let first = document.project.clips.first { selectedClip = first.id; selectedMedia = first.mediaID; rangeStart = first.start; rangeEnd = first.end }
        else { selectedClip = nil }
    }
    func importTake(_ take: VideoTake, store: TakeStore) async {
        importing = true; pause(); defer { importing = false }
        do { let id = try await document.importVideo(url: store.url(for: take), name: take.title, origin: "take:" + take.filename); openSource(id) }
        catch { message = error.localizedDescription }
    }
    func importFile(_ url: URL, name: String? = nil) async {
        importing = true; pause(); defer { importing = false }
        do {
            let name = name ?? url.deletingPathExtension().lastPathComponent
            let id: UUID
            if PhotoClipEngine.isImage(url) { id = try await document.importImage(url: url, name: name) }
            else { id = try await document.importVideo(url: url, name: name) }
            openSource(id)
            if media?.isStillImage == true { addSelection() }
        }
        catch { message = error.localizedDescription }
    }
    func cancelExport() { if exporting { cancellingExport = true }; exporter?.cancelExport() }
    func export(takes: TakeStore) async {
        guard !exporting else { return }
        pause(); buildTask?.cancel(); previewExporter?.cancelExport(); previewGeneration += 1; building = false; exporting = true; cancellingExport = false; exportProgress = 0; exportedURL = nil
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        let temporary = document.directory.appendingPathComponent("Render", isDirectory: true)
        let output = temporary.appendingPathComponent(UUID().uuidString + ".partial.mov")
        var progressTask: Task<Void, Never>?
        defer { progressTask?.cancel(); exporter = nil; exporting = false;
            #if canImport(UIKit)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
            try? FileManager.default.removeItem(at: output) }
        do {
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            let result = try await SequenceEngine.build(document.project, directory: document.directory, shouldCancel: { self.cancellingExport })
            if cancellingExport { throw CancellationError() }
            guard let session = AVAssetExportSession(asset: result.asset, presetName: AVAssetExportPresetHighestQuality) else { throw EditFailure.unsupportedMedia }
            exporter = session
            session.videoComposition = result.video; session.audioMix = result.audio; session.audioTimePitchAlgorithm = .timeDomain
            session.timeRange = CMTimeRange(start: .zero, duration: SequenceEngine.time(result.layout.duration)); session.metadata = []
            progressTask = Task { [weak self] in
                while !Task.isCancelled {
                    self?.exportProgress = Double(session.progress)
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { break }
                }
            }
            if #available(iOS 18.0, *) { try await session.export(to: output, as: .mov) }
            else { session.outputURL = output; session.outputFileType = .mov; await session.export(); if session.status != .completed { throw session.error ?? CancellationError() } }
            let destination = takes.newURL()
            try FileManager.default.moveItem(at: output, to: destination)
            takes.finish(url: destination, title: document.project.name)
            exportProgress = 1; exportedURL = destination
            message = takes.error.map { "The video was rendered, but its library details need attention: " + $0 } ?? "Your finished sequence is in My takes. The draft and original clips are still here."
        } catch {
            message = (error is CancellationError || exporter?.status == .cancelled) ? "Export cancelled. Your draft is saved; you can export again." : "Couldn't export: \(error.localizedDescription)"
        }
    }
    func stop() {
        pause(); seekGeneration += 1; previewGeneration += 1; buildTask?.cancel(); cancelExport()
        previewExporter?.cancelExport(); rateObservation = nil; itemObservation = nil
        if let previewFailureObserver { NotificationCenter.default.removeObserver(previewFailureObserver); self.previewFailureObserver = nil }
        player.replaceCurrentItem(with: nil)
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        if let observer { player.removeTimeObserver(observer); self.observer = nil }
    }
}
