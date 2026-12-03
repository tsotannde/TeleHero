import SwiftUI

struct ScriptEditor: View {
    @State var script: Script
    @StateObject private var queue: ScriptQueue
    init(script: Script, store: ScriptStore, takes: TakeStore) {
        _script = State(initialValue: script); self.store = store; self.takes = takes
        _queue = StateObject(wrappedValue: ScriptQueue(script: script))
    }
    @ObservedObject var store: ScriptStore
    @ObservedObject var takes: TakeStore
    @Environment(\.dismiss) private var dismiss
    @State private var rehearsing = false
    @State private var recording = false
    @State private var switchToRecording = false
    @State private var lineView = false
    @State private var showSetup = false
    @State private var pendingLaunch: Bool?
    @State private var original: String?
    @State private var targetSeconds = 60.0
    @AppStorage("heroSpeed") private var speed = 130.0
    @FocusState private var focused: Bool
    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 900
            VStack(spacing: 0) {
                header(wide: wide)
                Divider()
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Label("\(script.words) words", systemImage: "text.alignleft")
                            Spacer()
                            Label(store.saveError == nil ? "Saved on device" : "Not saved", systemImage: store.saveError == nil ? "checkmark.circle" : "exclamationmark.circle")
                        }.font(.caption).foregroundStyle(HeroStyle.muted)
                        TextField("Give your story a title", text: $script.title).font(.system(.largeTitle, design: .serif, weight: .medium)).focused($focused)
                        HStack {
                            Picker("Category", selection: Binding(get: { script.category ?? "Personal" }, set: { script.category = $0 })) { ForEach(["Personal", "Social", "Work"], id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu)
                            Spacer()
                            Menu {
                                Button("Sentence → line", systemImage: "text.badge.plus") { original = script.text; script.text = ScriptTools.sentenceLines(script.text) }
                                if let original { Button("Undo formatting", systemImage: "arrow.uturn.backward") { script.text = original; self.original = nil } }
                            } label: { Image(systemName: "wand.and.stars").frame(width: 44, height: 44) }.accessibilityLabel("Script tools")
                            Button { lineView.toggle(); focused = false } label: { Image(systemName: lineView ? "pencil" : "list.number").frame(width: 44, height: 44) }.accessibilityLabel(lineView ? "Edit text" : "View line cues")
                        }.font(.subheadline)
                        Divider()
                        if lineView {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 22) {
                                    ForEach(Array(script.lines.enumerated()), id: \.offset) { index, line in
                                        HStack(alignment: .top, spacing: 16) {
                                            Text(String(format: "%02d", index + 1)).font(.caption.monospacedDigit()).foregroundStyle(HeroStyle.orange).frame(width: 26).padding(.top, 5)
                                            Text(line).font(.system(.title3, design: .serif)).frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }.padding(.vertical, 8)
                            }
                        } else {
                            ZStack(alignment: .topLeading) {
                                if script.text.isEmpty { Text("Write or paste your words here.\n\nA new line for each thought.\nA little room to breathe.").foregroundStyle(HeroStyle.muted.opacity(0.65)).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                                TextEditor(text: $script.text).scrollContentBackground(.hidden).focused($focused).accessibilityLabel("Script text")
                            }.font(.system(.title3, design: .serif)).lineSpacing(8).frame(maxHeight: .infinity)
                        }
                    }.padding(wide ? 36 : 22).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
                    if wide { Divider(); ScrollView { setupPanel }.frame(width: 300).background(HeroStyle.paper) }
                }
                if !wide {
                    HStack(spacing: 12) {
                        Button { launch(record: false) } label: { Label("Practice", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 16).background(HeroStyle.ink, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }
                        Button { launch(record: true) } label: { Label("Record video", systemImage: "record.circle").frame(maxWidth: .infinity).padding(.vertical, 16).background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }
                    }.font(.subheadline.weight(.semibold)).disabled(script.lines.isEmpty).opacity(script.lines.isEmpty ? 0.5 : 1).padding(16).background(HeroStyle.paper)
                }
            }
        }.background(HeroStyle.paper).foregroundStyle(HeroStyle.ink).tint(HeroStyle.orange).preferredColorScheme(.light)
            .sheet(isPresented: $showSetup, onDismiss: { if let pendingLaunch { self.pendingLaunch = nil; launch(record: pendingLaunch) } }) { NavigationStack { ScrollView { setupPanel }.background(HeroStyle.paper).navigationTitle("Reading setup").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSetup = false } } } } }
            .fullScreenCover(isPresented: $rehearsing, onDismiss: {
                if switchToRecording { switchToRecording = false; recording = true }
            }) { RehearsalView(script: script, library: store.scripts, queue: queue, recordAction: { switchToRecording = true; rehearsing = false }) }
            .fullScreenCover(isPresented: $recording) { RecordingStudio(script: script, takes: takes, library: store.scripts, queue: queue) }
            .onChange(of: script) { _, _ in persist() }
            .alert("Couldn't save changes", isPresented: Binding(get: { store.saveError != nil }, set: { if !$0 { store.saveError = nil } })) { Button("OK") { store.saveError = nil } } message: { Text(store.saveError ?? "") }
    }
    private func header(wide: Bool) -> some View {
        HStack(spacing: 12) {
            Button { persist(); dismiss() } label: { Label(wide ? "Library" : "Done", systemImage: "chevron.left").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
            Spacer()
            if wide { Eyebrow(text: "Script studio") }
            Spacer(minLength: 0)
            Button { script.favorite = !(script.favorite ?? false) } label: { Image(systemName: script.favorite == true ? "star.fill" : "star").frame(width: 44, height: 44) }.accessibilityLabel("Favorite script")
            if !wide { Button { focused = false; showSetup = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel("Reading setup") }
            ShareLink(item: script.text) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
            if focused { Button { focused = false } label: { Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44) }.accessibilityLabel("Hide keyboard") }
        }.padding(.horizontal, 20).padding(.vertical, 8)
    }
    private var setupPanel: some View {
        VStack(alignment: .leading, spacing: 24) {
            Eyebrow(text: "Make it feel natural")
            Text("Find your flow.").font(.system(.title, design: .serif, weight: .medium))
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text("Reading pace").font(.subheadline.weight(.semibold)); Spacer(); Text("\(Int(speed)) wpm").font(.caption.monospacedDigit()).foregroundStyle(HeroStyle.orange) }
                Slider(value: $speed, in: 10...260, step: 1).accessibilityLabel("Reading pace")
                Label("About \(Int(ceil(Double(script.words) / speed * 60))) seconds", systemImage: "clock").font(.caption).foregroundStyle(HeroStyle.muted)
            }.padding(18).heroSurface()
            VStack(alignment: .leading, spacing: 14) {
                Text("Have a time limit?").font(.subheadline.weight(.semibold))
                Text("\(Int(targetSeconds)) seconds").font(.system(.title2, design: .rounded, weight: .semibold))
                Slider(value: $targetSeconds, in: 15...300, step: 5).accessibilityLabel("Target duration")
                Text("Suggested pace: \(Int(Double(script.words) / targetSeconds * 60)) wpm").font(.caption).foregroundStyle(HeroStyle.muted)
                if Double(script.words) / targetSeconds * 60 > 260 || Double(script.words) / targetSeconds * 60 < 10 { Text("Outside the 10–260 wpm range. Adjust your script or time limit.").font(.caption).foregroundStyle(HeroStyle.orange) }
                Button("Apply suggested pace") { speed = ScriptTools.speed(words: script.words, seconds: targetSeconds) }.font(.caption.weight(.semibold))
            }.padding(18).heroSurface()
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "text.alignleft").foregroundStyle(HeroStyle.orange)
                Text("One thought. One line.").font(.subheadline.weight(.semibold))
                Text("Use line breaks as breathing room. Preview your cues before the camera rolls.").font(.caption).foregroundStyle(HeroStyle.muted)
            }.padding(18)
            HeroButton(title: "Record video", icon: "record.circle") { launch(record: true) }.disabled(script.lines.isEmpty)
            Button { launch(record: false) } label: { Label("Practice without recording", systemImage: "play").font(.subheadline).frame(maxWidth: .infinity).padding(.vertical, 14) }.disabled(script.lines.isEmpty)
        }.padding(24)
    }
    private func launch(record: Bool) {
        if showSetup { pendingLaunch = record; showSetup = false; return }
        focused = false; persist(); queue.update(script); if record { recording = true } else { rehearsing = true } }
    private func persist() { if !script.title.isEmpty || !script.text.isEmpty { store.update(script) } }
}
