import SwiftUI
import Combine

@MainActor final class ScriptQueue: ObservableObject {
    @Published private(set) var items: [Script]
    @Published private(set) var currentID: UUID
    var current: Script { items.first { $0.id == currentID } ?? items[0] }
    var index: Int { items.firstIndex { $0.id == currentID } ?? 0 }
    init(script: Script) { items = [script]; currentID = script.id }
    func select(_ id: UUID) { if items.contains(where: { $0.id == id }) { currentID = id } }
    func step(_ offset: Int) { let next = index + offset; if items.indices.contains(next) { currentID = items[next].id } }
    func append(_ script: Script) { if !script.lines.isEmpty && !items.contains(where: { $0.id == script.id }) { items.append(script) } }
    func update(_ script: Script) { if let index = items.firstIndex(where: { $0.id == script.id }) { items[index] = script } }
    func remove(_ id: UUID) { guard items.count > 1, id != currentID else { return }; items.removeAll { $0.id == id } }
    func move(_ id: UUID, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
    }
}

struct ScriptQueuePanel: View {
    @ObservedObject var queue: ScriptQueue
    let library: [Script]
    @State private var search = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Script queue", systemImage: "list.bullet.rectangle").font(.headline)
            Text("\(queue.index + 1) of \(queue.items.count) · Tap a script to read it. Switching pauses the text.").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, script in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { queue.select(script.id) } label: {
                                HStack { Text(String(format: "%02d", index + 1)).monospacedDigit(); Text(script.title.isEmpty ? "Untitled script" : script.title).lineLimit(2); Spacer(); if script.id == queue.currentID { Image(systemName: "play.circle.fill") } }.frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain).foregroundStyle(script.id == queue.currentID ? HeroStyle.orange : .primary)
                            HStack {
                                Text("\(script.words) words").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button { queue.move(script.id, by: -1) } label: { Image(systemName: "arrow.up").frame(width: 40, height: 44) }.disabled(index == 0).accessibilityLabel("Move \(script.title) earlier")
                                Button { queue.move(script.id, by: 1) } label: { Image(systemName: "arrow.down").frame(width: 40, height: 44) }.disabled(index == queue.items.count - 1).accessibilityLabel("Move \(script.title) later")
                                Button { queue.remove(script.id) } label: { Image(systemName: "minus.circle").frame(width: 40, height: 44) }.disabled(script.id == queue.currentID).accessibilityLabel("Remove \(script.title) from queue")
                            }.buttonStyle(.borderless).controlSize(.regular)
                        }.padding(12).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Divider().padding(.vertical, 8)
                    TextField("Find a script to add", text: $search).textFieldStyle(.plain).padding(12).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                    ForEach(library.filter { candidate in !candidate.lines.isEmpty && !queue.items.contains(where: { $0.id == candidate.id }) && (search.isEmpty || candidate.title.localizedCaseInsensitiveContains(search)) }) { script in
                        Button { queue.append(script) } label: { HStack { Image(systemName: "plus.circle.fill"); Text(script.title.isEmpty ? "Untitled script" : script.title).lineLimit(2); Spacer() }.padding(.vertical, 10) }.buttonStyle(.plain)
                    }
                    if library.allSatisfy({ candidate in candidate.lines.isEmpty || queue.items.contains(where: { $0.id == candidate.id }) }) { Text("All available scripts are queued. Create more in your library.").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.padding(18).tint(HeroStyle.orange)
    }
}

struct QueueTransport: View {
    @ObservedObject var queue: ScriptQueue
    let open: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Button { queue.step(-1) } label: { Image(systemName: "backward.end.fill").frame(width: 38, height: 44) }.disabled(queue.index == 0).accessibilityLabel("Previous script")
            Button(action: open) {
                VStack(spacing: 3) { Text(queue.current.title.isEmpty ? "Untitled script" : queue.current.title).lineLimit(1); Text("Script \(queue.index + 1) of \(queue.items.count) · Queue").font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
            }.buttonStyle(.plain).accessibilityLabel("Open script queue")
            Button { queue.step(1) } label: { Image(systemName: "forward.end.fill").frame(width: 38, height: 44) }.disabled(queue.index == queue.items.count - 1).accessibilityLabel("Next script")
        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 8)
    }
}
