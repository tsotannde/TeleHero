import SwiftUI
import Combine

struct Script: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    var updated = Date()
    var favorite: Bool? = false
    var category: String? = nil
    var words: Int { text.split(whereSeparator: { $0.isWhitespace }).count }
    var lines: [String] { text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    var duration: String {
        let seconds = Int(Double(words) / 130 * 60)
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
    static let welcome = Script(title: "Your next great take", text: "Hey, welcome to TeleHero.\n\nYou have something worth saying.\nLet's make it easier to say it.\n\nPaste your script, find your pace,\nand keep your eyes close to the camera.\n\nTake a breath. You've got this.")
}

@MainActor final class ScriptStore: ObservableObject {
    @Published var scripts: [Script] = []
    @Published var saveError: String?
    private let url: URL
    init(storageDirectory: URL? = nil) {
        let directory = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TeleHero", isDirectory: true)
        url = directory.appendingPathComponent("scripts.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url.path) {
                scripts = try JSONDecoder().decode([Script].self, from: Data(contentsOf: url))
            } else {
                scripts = [.welcome]
                persist()
            }
        } catch { saveError = "Your script library could not be loaded. \(error.localizedDescription)" }
    }
    func update(_ script: Script) {
        var script = script
        script.updated = Date()
        if let index = scripts.firstIndex(where: { $0.id == script.id }) { scripts[index] = script }
        else { scripts.insert(script, at: 0) }
        persist()
    }
    func delete(_ script: Script) { scripts.removeAll { $0.id == script.id }; persist() }
    func duplicate(_ script: Script) {
        var copy = script; copy.id = UUID(); copy.title += " copy"; update(copy)
    }
    func toggleFavorite(_ script: Script) { var copy = script; copy.favorite = !(copy.favorite ?? false); update(copy) }
    private func persist() {
        do { try JSONEncoder().encode(scripts).write(to: url, options: .atomic); saveError = nil }
        catch { saveError = "Your changes could not be saved. \(error.localizedDescription)" }
    }
}

enum HeroStyle {
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.94)
    static let ink = Color(red: 0.16, green: 0.20, blue: 0.18)
    static let orange = Color(red: 0.88, green: 0.29, blue: 0.12)
    static let muted = Color(red: 0.43, green: 0.46, blue: 0.43)
}

struct HeroButton: View {
    let title: String
    var icon = "arrow.right"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack { Text(title); Spacer(); Image(systemName: icon) }
                .font(.headline).padding(18).foregroundStyle(.white)
                .background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }
}

struct ScriptTemplate: Identifiable {
    let id: String
    let icon: String
    let detail: String
    let text: String
    static let all: [ScriptTemplate] = [
        .init(id: "Quick intro", icon: "person.wave.2", detail: "Introduce yourself in 30 seconds", text: "Hey, I'm [your name].\nI help [your audience] with [what you do].\n\nHere's what makes my approach different:\n[your unique perspective].\n\nIf that sounds like you, let's connect."),
        .init(id: "Product story", icon: "shippingbox", detail: "Problem → solution → next step", text: "Ever struggled with [the problem]?\nI did too.\n\nThat's why I created [your product].\nIt helps you [the main benefit].\n\nHere's how it works:\n[step one]\n[step two]\n[step three]\n\nTry it for yourself at [your link]."),
        .init(id: "Teach something", icon: "lightbulb", detail: "One idea your audience can use today", text: "Here's one thing I wish I'd learned sooner.\n[the main idea]\n\nMost people think [common misconception].\nBut here's what actually works:\n[your explanation].\n\nFor example, [a concrete example].\n\nTry this today: [one small action]."),
        .init(id: "Social hook", icon: "bolt", detail: "A short video with a clear payoff", text: "Stop scrolling if you [your audience's problem].\n\nHere are three things that helped me.\nOne: [first tip].\nTwo: [second tip].\nThree: [third tip].\n\nSave this for the next time you [situation].")
    ]
}

enum ScriptTools {
    static func sentenceLines(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { paragraph in
            paragraph.replacingOccurrences(of: #"([.!?])\s+(?=\S)"#, with: "$1\n", options: .regularExpression)
        }.joined(separator: "\n")
    }
    static func speed(words: Int, seconds: Double) -> Double { min(260, max(10, Double(words) / max(1, seconds) * 60)) }
}
