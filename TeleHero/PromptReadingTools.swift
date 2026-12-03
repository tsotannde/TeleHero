import SwiftUI

struct PromptKeyboardControls: UIViewRepresentable {
    let enabled: Bool
    let playPause: () -> Void
    let restart: () -> Void
    let previous: () -> Void
    let next: () -> Void
    let slower: () -> Void
    let faster: () -> Void
    func makeUIView(context: Context) -> PromptKeyView { PromptKeyView() }
    func updateUIView(_ view: PromptKeyView, context: Context) {
        view.actions = [" ": playPause, "r": restart, UIKeyCommand.inputLeftArrow: previous, UIKeyCommand.inputRightArrow: next, UIKeyCommand.inputDownArrow: slower, UIKeyCommand.inputUpArrow: faster]
        view.enabled = enabled
    }
    static func dismantleUIView(_ view: PromptKeyView, coordinator: ()) { view.resignFirstResponder() }
}
@MainActor final class PromptKeyView: UIView {
    var actions: [String: () -> Void] = [:]
    var enabled = false {
        didSet {
            if enabled && !oldValue && window != nil { becomeFirstResponder() }
            else if !enabled { resignFirstResponder() }
        }
    }
    override var canBecomeFirstResponder: Bool { enabled }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && enabled {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.enabled else { return }
                self.becomeFirstResponder()
            }
        }
    }
    override var keyCommands: [UIKeyCommand]? {
        guard enabled else { return [] }
        return actions.keys.map { input in
            let command = UIKeyCommand(input: input, modifierFlags: [], action: #selector(handle(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }
    @objc private func handle(_ command: UIKeyCommand) { if let key = command.input { actions[key]?() } }
}
struct PromptReadingOptions: View {
    @AppStorage("heroReadingWidth") private var width = 640.0
    @AppStorage("heroGuide") private var guide = false
    var body: some View {
        Toggle("Reading guide", isOn: $guide)
        Text("A small orange marker helps you keep your place.").font(.caption).foregroundStyle(.secondary)
        HStack { Text("Reading width"); Spacer(); Text("\(Int(width)) pt").foregroundStyle(.secondary) }
        Slider(value: $width, in: 240...900, step: 20).accessibilityLabel("Reading width")
        Text("Narrow the text to reduce eye movement. Width adapts to smaller screens.").font(.caption).foregroundStyle(.secondary)
    }
}
struct ReadingGuide: View {
    let fontSize: Double
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HeroStyle.orange).padding(.top, 30 + max(0, fontSize - 18) / 2).padding(.leading, 2).allowsHitTesting(false).accessibilityHidden(true)
    }
}
