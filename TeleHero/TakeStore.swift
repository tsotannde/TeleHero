import Foundation
import Combine

struct VideoTake: Codable, Identifiable {
    var id: String { filename }
    let filename: String
    var title: String
    let created: Date
    var favorite: Bool
}

@MainActor final class TakeStore: ObservableObject {
    @Published private(set) var takes: [VideoTake] = []
    @Published var error: String?
    let directory: URL
    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TeleHero/Takes", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
            let manifest = self.directory.appendingPathComponent("takes.json")
            if FileManager.default.fileExists(atPath: manifest.path) {
                do {
                    let decoded = try JSONDecoder().decode([VideoTake].self, from: Data(contentsOf: manifest))
                    var seen = Set<String>()
                    takes = decoded.filter {
                        $0.filename == URL(fileURLWithPath: $0.filename).lastPathComponent && !$0.filename.contains("\\") &&
                        $0.filename.hasSuffix(".mov") && FileManager.default.fileExists(atPath: self.directory.appendingPathComponent($0.filename).path) && seen.insert($0.filename).inserted
                    }
                } catch {
                    let backup = self.directory.appendingPathComponent("takes-recovery-" + UUID().uuidString + ".json")
                    try? FileManager.default.copyItem(at: manifest, to: backup)
                    self.error = "The takes index was unreadable. Existing videos have been recovered from this device."
                }
            }
            let known = Set(takes.map(\.filename))
            for file in try FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey]) where file.pathExtension == "mov" && !known.contains(file.lastPathComponent) {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                takes.append(VideoTake(filename: file.lastPathComponent, title: "Recovered take", created: (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date(), favorite: false))
            }
            takes.sort { $0.created > $1.created }
        } catch { self.error = "Couldn't load your takes: \(error.localizedDescription)" }
    }
    func url(for take: VideoTake) -> URL { directory.appendingPathComponent(take.filename) }
    func newURL() -> URL { directory.appendingPathComponent(UUID().uuidString + ".mov") }
    func finish(url: URL, title: String) {
        guard FileManager.default.fileExists(atPath: url.path) else { error = "The recording file wasn't created."; return }
        takes.insert(VideoTake(filename: url.lastPathComponent, title: title.isEmpty ? "Untitled take" : title, created: Date(), favorite: false), at: 0)
        save()
    }
    func toggleFavorite(_ take: VideoTake) {
        if let index = takes.firstIndex(where: { $0.id == take.id }) { takes[index].favorite.toggle(); save() }
    }
    func delete(_ take: VideoTake) {
        do { try FileManager.default.removeItem(at: url(for: take)); takes.removeAll { $0.id == take.id }; save() }
        catch { self.error = "Couldn't delete this take: \(error.localizedDescription)" }
    }
    private func save() {
        do { try JSONEncoder().encode(takes).write(to: directory.appendingPathComponent("takes.json"), options: .atomic); error = nil }
        catch { self.error = "The video is on your device, but its details couldn't be saved: \(error.localizedDescription)" }
    }
}
