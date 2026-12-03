import Foundation
import Combine

// Edit decisions are separate from source files. No operation rewrites source media.
enum EditCanvas: String, Codable, CaseIterable { case original = "Original", portrait = "9:16", square = "1:1", landscape = "16:9"
    var ratio: Double? { switch self { case .original: nil; case .portrait: 9.0 / 16; case .square: 1; case .landscape: 16.0 / 9 } }
}
enum EditResolution: String, Codable, CaseIterable { case hd720 = "720p", hd1080 = "1080p", uhd4K = "4K"
    var longEdge: Double { switch self { case .hd720: 1280; case .hd1080: 1920; case .uhd4K: 3840 } }
}
enum EditFraming: String, Codable, CaseIterable { case fit = "Fit", fill = "Fill" }
enum EditTransition: String, Codable, CaseIterable { case cut = "Cut", dissolve = "Dissolve" }
struct EditMedia: Identifiable, Codable, Equatable {
    var id: UUID
    var filename: String
    var name: String
    var duration: Double
    var width: Double
    var height: Double
    var frameRate: Double
    var origin: String?
    var isStillImage: Bool? = nil
    var hasAudio: Bool? = nil
    var frame: Double { min(duration, 1 / max(1, min(120, frameRate))) }
}
struct EditClip: Identifiable, Codable, Equatable {
    var id = UUID()
    var mediaID: UUID
    var start: Double
    var end: Double
    var speed = 1.0
    var volume = 1.0
    var framing = EditFraming.fit
    var zoom = 1.0
    var offsetX = 0.0
    var offsetY = 0.0
    var transition = EditTransition.cut
    var duration: Double { (end - start) / speed }
}
struct EditMusic: Codable, Equatable {
    var filename: String
    var name: String
    var sourceDuration: Double
    var start = 0.0
    var end: Double
    var offset = 0.0
    var volume = 0.18
    var fade = 0.5
}
struct EditProject: Identifiable, Codable, Equatable {
    var schemaVersion = 1
    var id = UUID()
    var name = "Untitled edit"
    var updated = Date()
    var media: [EditMedia] = []
    var clips: [EditClip] = []
    var music: EditMusic? = nil
    var canvas = EditCanvas.original
    var resolution = EditResolution.hd1080
    var frameRate = 30
    func source(_ clip: EditClip) -> EditMedia? { media.first { $0.id == clip.mediaID } }
    func validated() throws -> Self {
        guard schemaVersion == 1, name.count <= 200, media.count <= 500, clips.count <= 1000,
              Set(media.map(\.id)).count == media.count, Set(clips.map(\.id)).count == clips.count,
              [24, 25, 30, 60].contains(frameRate) else { throw EditFailure.invalidProject }
        for item in media {
            guard item.filename == URL(fileURLWithPath: item.filename).lastPathComponent, !item.filename.isEmpty, item.filename != ".", item.filename != "..", !item.filename.contains("/"), !item.filename.contains("\\"),
                  item.duration.isFinite, item.duration > 0, item.width.isFinite, item.width > 0,
                  item.height.isFinite, item.height > 0, item.frameRate.isFinite, item.frameRate > 0 else { throw EditFailure.invalidProject }
        }
        if let music {
            guard music.filename == URL(fileURLWithPath: music.filename).lastPathComponent, !music.filename.isEmpty, ![".", ".."].contains(music.filename),
                  !music.filename.contains("/"), !music.filename.contains("\\"), music.sourceDuration.isFinite, music.sourceDuration > 0,
                  music.start.isFinite, music.end.isFinite, music.start >= 0, music.end <= music.sourceDuration + 0.005, music.end - music.start >= 0.01,
                  music.offset.isFinite, music.offset >= 0, music.volume.isFinite, (0...1).contains(music.volume), music.fade.isFinite, (0...3).contains(music.fade) else { throw EditFailure.invalidProject }
        }
        for clip in clips {
            guard let item = source(clip), clip.start.isFinite, clip.end.isFinite, clip.start >= 0,
                  clip.end <= item.duration + 0.005, clip.end - clip.start >= item.frame * 0.9,
                  clip.speed.isFinite, (0.25...4).contains(clip.speed), clip.volume.isFinite, (0...2).contains(clip.volume),
                  clip.zoom.isFinite, (1...3).contains(clip.zoom), clip.offsetX.isFinite, (-1...1).contains(clip.offsetX),
                  clip.offsetY.isFinite, (-1...1).contains(clip.offsetY) else { throw EditFailure.invalidProject }
        }
        return self
    }
}
enum EditFailure: LocalizedError {
    case invalidProject, missingMedia(String), unsupportedMedia, unsupportedAudio, emptySequence
    var errorDescription: String? {
        switch self {
        case .invalidProject: "This edit contains invalid timing or unsupported project data. The last saved draft has been kept."
        case .missingMedia(let name): "The project media for ‘\(name)’ is unavailable. Restore that file or remove its clips before exporting."
        case .unsupportedAudio: "This file doesn’t contain readable audio. Try an M4A, MP3, or WAV file."
        case .unsupportedMedia: "This file doesn't contain a readable video track. Try another MOV or MP4 video."
        case .emptySequence: "Add at least one clip to the timeline first."
        }
    }
}
struct EditPlacement: Equatable {
    var clip: EditClip
    var start: Double
    var end: Double
    var incoming: Double
    var outgoing: Double
}
struct EditLayout {
    let placements: [EditPlacement]
    var duration: Double { placements.last?.end ?? 0 }
    init(project: EditProject) {
        var overlaps = [Double](repeating: 0, count: project.clips.count)
        if project.clips.count > 1 {
            for index in 0..<(project.clips.count - 1) where project.clips[index].transition == .dissolve {
                overlaps[index] = min(0.4, project.clips[index].duration / 2, project.clips[index + 1].duration / 2)
            }
        }
        var result: [EditPlacement] = [], cursor = 0.0
        for (index, clip) in project.clips.enumerated() {
            let incoming = index > 0 ? overlaps[index - 1] : 0
            result.append(EditPlacement(clip: clip, start: cursor, end: cursor + clip.duration, incoming: incoming, outgoing: overlaps[index]))
            cursor += clip.duration - overlaps[index]
        }
        placements = result
    }
    func placement(at time: Double) -> EditPlacement? {
        placements.last { time >= $0.start - 0.00001 && time < $0.end - 0.00001 } ?? placements.last
    }
}

@MainActor final class EditDocument: ObservableObject, Identifiable {
    nonisolated let id: UUID
    @Published private(set) var project: EditProject
    @Published private(set) var revision = 0
    @Published var error: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    let directory: URL
    private var undoStack: [EditProject] = []
    private var redoStack: [EditProject] = []
    init(project: EditProject, directory: URL) { self.id = project.id; self.project = project; self.directory = directory }
    var layout: EditLayout { EditLayout(project: project) }
    func mediaURL(_ media: EditMedia) -> URL { directory.appendingPathComponent("Media", isDirectory: true).appendingPathComponent(media.filename) }
    private func persist(_ project: EditProject) throws {
        _ = try project.validated()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("project.json")
        // Keep a separately validated recovery copy before the atomic replacement.
        if let data = try? Data(contentsOf: target), let old = try? JSONDecoder().decode(EditProject.self, from: data), (try? old.validated()) != nil {
            try data.write(to: directory.appendingPathComponent("project.previous.json"), options: .atomic)
        }
        try JSONEncoder().encode(project).write(to: target, options: .atomic)
    }
    @discardableResult func change(_ action: (inout EditProject) -> Void) -> Bool {
        var next = project; action(&next)
        guard next != project else { return false }
        next.updated = Date()
        do {
            try persist(next); undoStack.append(project); if undoStack.count > 60 { undoStack.removeFirst() }; redoStack = []
            project = next; revision += 1; canUndo = !undoStack.isEmpty; canRedo = false; error = nil; return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func undo() {
        guard let previous = undoStack.last else { return }
        do { var value = previous; value.updated = Date(); try persist(value); redoStack.append(project); undoStack.removeLast(); project = value; revision += 1; canUndo = !undoStack.isEmpty; canRedo = true }
        catch { self.error = error.localizedDescription }
    }
    func redo() {
        guard let next = redoStack.last else { return }
        do { var value = next; value.updated = Date(); try persist(value); undoStack.append(project); redoStack.removeLast(); project = value; revision += 1; canUndo = true; canRedo = !redoStack.isEmpty }
        catch { self.error = error.localizedDescription }
    }
    func append(mediaID: UUID, start: Double, end: Double) -> UUID? {
        let clip = EditClip(mediaID: mediaID, start: start, end: end)
        return change { $0.clips.append(clip) } ? clip.id : nil
    }
    func updateClip(_ id: UUID, _ action: (inout EditClip) -> Void) { change { if let i = $0.clips.firstIndex(where: { $0.id == id }) { action(&$0.clips[i]) } } }
    func remove(_ id: UUID) { change { $0.clips.removeAll { $0.id == id } } }
    func duplicate(_ id: UUID) -> UUID? {
        guard let index = project.clips.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = project.clips[index]; copy.id = UUID()
        return change { $0.clips.insert(copy, at: index + 1) } ? copy.id : nil
    }
    func move(_ id: UUID, before target: UUID) { move(id, relativeTo: target, after: false) }
    func move(_ id: UUID, relativeTo target: UUID, after: Bool) {
        guard id != target, project.clips.contains(where: { $0.id == target }) else { return }
        change { value in
            guard let old = value.clips.firstIndex(where: { $0.id == id }) else { return }
            let clip = value.clips.remove(at: old)
            if let position = value.clips.firstIndex(where: { $0.id == target }) { value.clips.insert(clip, at: position + (after ? 1 : 0)) }
        }
    }
    func moveClips(from offsets: IndexSet, to destination: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy({ project.clips.indices.contains($0) }), (0...project.clips.count).contains(destination) else { return }
        change { value in
            let moving = offsets.sorted().map { value.clips[$0] }
            for index in offsets.sorted(by: >) { value.clips.remove(at: index) }
            let insertion = destination - offsets.filter { $0 < destination }.count
            value.clips.insert(contentsOf: moving, at: insertion)
        }
    }
    func move(_ id: UUID, by delta: Int) {
        change { value in guard let i = value.clips.firstIndex(where: { $0.id == id }), value.clips.indices.contains(i + delta) else { return }; value.clips.swapAt(i, i + delta) }
    }
    func split(_ id: UUID, at sourceTime: Double) -> UUID? {
        guard let index = project.clips.firstIndex(where: { $0.id == id }), let media = project.source(project.clips[index]) else { return nil }
        let current = project.clips[index]
        let time = (sourceTime / media.frame).rounded() * media.frame
        guard time - current.start >= media.frame * 0.9, current.end - time >= media.frame * 0.9 else { return nil }
        var right = current; right.id = UUID(); right.start = time
        return change { $0.clips[index].end = time; $0.clips[index].transition = .cut; $0.clips.insert(right, at: index + 1) } ? right.id : nil
    }
    func saveInitial() throws { try persist(project) }
}

@MainActor final class EditLibrary: ObservableObject {
    @Published private(set) var projects: [EditProject] = []
    @Published var error: String?
    let root: URL
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TeleHero/Edits", isDirectory: true)
        reload()
    }
    func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func reload() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var recovered = false, unreadable = false
            projects = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).compactMap { directory in
                guard let id = UUID(uuidString: directory.lastPathComponent) else { return nil }
                for filename in ["project.json", "project.previous.json"] {
                    if let data = try? Data(contentsOf: directory.appendingPathComponent(filename)), let value = try? JSONDecoder().decode(EditProject.self, from: data), value.id == id, (try? value.validated()) != nil {
                        if filename != "project.json" { recovered = true }
                        return value
                    }
                }
                unreadable = true; return nil
            }.sorted { $0.updated > $1.updated }
            if recovered { error = "A draft was recovered from its previous saved version." }
            else if unreadable { error = "An unreadable project was kept on disk. Other projects are available." }
        } catch { self.error = error.localizedDescription }
    }
    func create(name: String = "Untitled edit") throws -> EditDocument {
        var project = EditProject(); project.name = name
        let document = EditDocument(project: project, directory: folder(project.id)); try document.saveInitial(); reload(); return document
    }
    func open(_ project: EditProject) -> EditDocument { EditDocument(project: project, directory: folder(project.id)) }
}
