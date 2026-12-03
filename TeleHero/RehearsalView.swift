import SwiftUI
import UIKit
import Combine

enum PromptLayout: String, CaseIterable { case text = "Text", overlay = "Overlay", split = "Split" }
enum PromptMode: String, CaseIterable { case continuous = "Scroll", lines = "Line cues" }

struct RehearsalView: View {
    @StateObject private var queue: ScriptQueue
    let library: [Script]
    private var script: Script { queue.current }
    @State private var showQueue = false
    @State private var wideQueue = false
    init(script: Script, library: [Script] = [], queue: ScriptQueue? = nil, recordAction: (() -> Void)? = nil) {
        self.library = library; self.recordAction = recordAction
        _queue = StateObject(wrappedValue: queue ?? ScriptQueue(script: script))
    }
    var recordAction: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = RehearsalCamera()
    @AppStorage("heroSpeed") private var speed = 130.0
    @AppStorage("heroFontSize") private var fontSize = 32.0
    @AppStorage("heroLayout") private var layoutValue = PromptLayout.text.rawValue
    @AppStorage("heroMode") private var modeValue = PromptMode.continuous.rawValue
    @AppStorage("heroMirror") private var mirror = false
    @AppStorage("heroCountdown") private var useCountdown = true
    @AppStorage("heroSpacing") private var lineSpacing = 12.0
    @AppStorage("heroLoop") private var loop = false
    @AppStorage("heroAutoCues") private var autoCues = true
    @AppStorage("heroOpacity") private var overlayOpacity = 0.65
    @AppStorage("heroReadingWidth") private var readingWidth = 640.0
    @AppStorage("heroGuide") private var guide = false
    @State private var playing = false
    @State private var completed = false
    @State private var countdown = 0
    @State private var current = 0
    @State private var restartToken = 0
    @State private var settings = false
    @State private var elapsed = 0.0
    @State private var lastTimerTimestamp: TimeInterval?
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var layout: PromptLayout { PromptLayout(rawValue: layoutValue) ?? .text }
    private var mode: PromptMode { PromptMode(rawValue: modeValue) ?? .continuous }
    private var lines: [String] { script.lines }
    var body: some View {
        GeometryReader { window in
        let landscape = window.size.width > window.size.height && window.size.height < 600
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle()) }.accessibilityLabel("Close rehearsal")
                Spacer()
                VStack(spacing: 4) {
                    Text("PRACTICE MODE").font(.system(size: 10, weight: .bold)).tracking(2)
                    Text("Practice · not recording").lineLimit(1).minimumScaleFactor(0.8).font(.caption2).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if let recordAction { Button { playing = false; countdown = 0; camera.stop(); recordAction() } label: { Label("Record", systemImage: "record.circle").font(.caption.weight(.bold)).padding(.horizontal, 12).frame(height: 44).background(HeroStyle.orange, in: Capsule()) }.accessibilityLabel("Switch to video recording") }
                Button { playing = false; countdown = 0; settings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle()) }.accessibilityLabel("Reading settings")
            }.padding(.horizontal, 18).padding(.vertical, 10)
            QueueTransport(queue: queue) { showQueue.toggle() }
            if window.size.width >= 950 && showQueue {
                HStack(spacing: 0) { VStack { stage; playbackControls }; ScriptQueuePanel(queue: queue, library: library).frame(width: 320) }
            } else if landscape {
                HStack(spacing: 0) {
                    stage
                    ScrollView { playbackControls }.frame(width: 300)
                }
            } else {
                stage
                playbackControls
            }
        }.onChange(of: window.size.width, initial: true) { _, width in wideQueue = width >= 950 }
        }.background(Color(red: 0.07, green: 0.10, blue: 0.09)).foregroundStyle(.white)
            .preferredColorScheme(.dark)
            .background {
                PromptKeyboardControls(enabled: !showQueue && !settings, playPause: { togglePlayback() }, restart: { reset() }, previous: { queue.step(-1) }, next: { queue.step(1) }, slower: { speed = max(10, speed - 5) }, faster: { speed = min(260, speed + 5) }).frame(width: 0, height: 0).clipped()
            }
            .onChange(of: queue.currentID) { _, _ in reset() }
            .sheet(isPresented: Binding(get: { showQueue && !wideQueue }, set: { showQueue = $0 })) {
                NavigationStack { ScriptQueuePanel(queue: queue, library: library).navigationTitle("Script queue").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showQueue = false } } } }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $settings) { settingsPanel }
            .task(id: layoutValue) { if layout != .text { await camera.start() } else { camera.stop() } }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { camera.stop(); UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { playing = false; countdown = 0; camera.stop() }
                else if phase == .active && layout != .text && !camera.ready { Task { await camera.start() } }
            }
            .onReceive(timer) { _ in
                let now = ProcessInfo.processInfo.systemUptime
                let delta = lastTimerTimestamp.map { min(0.25, max(0, now - $0)) } ?? 0
                lastTimerTimestamp = now
                if countdown > 0 {
                    elapsed += delta
                    if elapsed >= 1 { elapsed = 0; countdown -= 1; if countdown == 0 { playing = true } }
                } else if playing && autoCues && mode == .lines && !lines.isEmpty {
                    elapsed += delta
                    let words = max(1, lines[current].split(whereSeparator: { $0.isWhitespace }).count)
                    if elapsed >= max(1, Double(words) / speed * 60) {
                        if current < lines.count - 1 { current += 1; elapsed = 0 }
                        else { finishPass() }
                    }
                }
            }
    }
    private var stage: some View {
            GeometryReader { geometry in
                ZStack {
                    if layout == .split {
                        if geometry.size.width > geometry.size.height {
                            HStack(spacing: 10) { prompt; cameraPanel }
                        } else {
                            VStack(spacing: 10) { prompt; cameraPanel.frame(height: geometry.size.height * 0.42) }
                        }
                    } else {
                        if layout == .overlay { cameraPanel }
                        prompt.padding(layout == .overlay ? 12 : 0)
                            .background(layout == .overlay ? Color.black.opacity(overlayOpacity) : .clear, in: RoundedRectangle(cornerRadius: 22))
                    }
                    if countdown > 0 {
                        Text("\(countdown)").font(.system(size: 90, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.65))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 24))
            }.padding(.horizontal, 18)
    }
    private var playbackControls: some View {
            VStack(spacing: 18) {
                HStack {
                    Label(completed ? "Rehearsal complete" : "\(Int(speed)) words / min", systemImage: completed ? "checkmark.circle" : "speedometer")
                    Spacer()
                    if mode == .lines { Text("\(min(current + 1, lines.count)) / \(lines.count) lines") }
                    else { Text("~\(Int(Double(script.words) / speed * 60)) sec") }
                }.font(.caption).foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 8) {
                    Button { reset() } label: { Image(systemName: "arrow.counterclockwise").font(.title2).frame(width: 48, height: 48) }.accessibilityLabel("Restart rehearsal")
                    if mode == .lines {
                        Button { move(-1) } label: { Image(systemName: "backward.end.fill").frame(width: 40, height: 48) }.disabled(current == 0).accessibilityLabel("Previous line")
                    }
                    Button { togglePlayback() } label: {
                        Label(countdown > 0 ? "Cancel" : playing ? "Pause" : completed ? "Again" : "Start", systemImage: playing || countdown > 0 ? "pause.fill" : "play.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 20).background(HeroStyle.orange, in: Capsule())
                    }
                    if mode == .lines {
                        Button { move(1) } label: { Image(systemName: "forward.end.fill").frame(width: 40, height: 48) }.disabled(current >= lines.count - 1).accessibilityLabel("Next line")
                    }
                }
                HStack(spacing: 12) {
                    Text("SLOW").font(.system(size: 9, weight: .bold)).tracking(1)
                    Slider(value: $speed, in: 10...260, step: 1).tint(HeroStyle.orange).accessibilityLabel("Reading speed")
                    Text("FAST").font(.system(size: 9, weight: .bold)).tracking(1)
                }.foregroundStyle(.white.opacity(0.5))
                if layout != .text { CameraZoomControl(camera: camera) }
            }.padding(22)
    }
    @ViewBuilder private var prompt: some View {
        if mode == .continuous {
            ScrollingPrompt(text: script.text, fontSize: fontSize, lineSpacing: lineSpacing, speed: speed, playing: playing, restartToken: restartToken, readingWidth: readingWidth) {
                finishPass()
            }.scaleEffect(x: mirror ? -1 : 1, y: 1).overlay(alignment: .topLeading) { if guide { ReadingGuide(fontSize: fontSize) } }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            Button {
                                current = index; elapsed = 0; completed = false
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Text(String(format: "%02d", index + 1)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(index == current ? HeroStyle.orange : .white.opacity(0.3)).padding(.top, 8)
                                    Text(line).font(.system(size: fontSize, weight: .medium)).lineSpacing(lineSpacing).multilineTextAlignment(.leading).foregroundStyle(.white.opacity(index == current ? 1 : 0.35)).frame(maxWidth: .infinity, alignment: .leading)
                                }.padding(12).background(index == current ? .white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).id(index)
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 28)
                }.onChange(of: current) { _, value in withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(value, anchor: .top) } }
                    .onChange(of: restartToken) { _, _ in proxy.scrollTo(0, anchor: .top) }
            }.scaleEffect(x: mirror ? -1 : 1, y: 1)
        }
    }
    private var cameraPanel: some View {
        ZStack {
            Color(red: 0.13, green: 0.18, blue: 0.16)
            CameraPreview(session: camera.session, active: camera.ready, onPreviewChange: { camera.previewing = $0 }, onZoomChange: { camera.setZoom($0) }).frame(maxWidth: .infinity, maxHeight: .infinity)
            if let message = camera.message {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash").font(.title)
                    Text(message).font(.caption).multilineTextAlignment(.center)
                    if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
                        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }.tint(HeroStyle.orange)
                    }
                }.padding(24)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 22))
    }
    private var settingsPanel: some View {
        NavigationStack {
            Form {
                Section("Stage layout") { Picker("Layout", selection: $layoutValue) { ForEach(PromptLayout.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) } }.pickerStyle(.segmented) }
                Section("Reading") {
                    Picker("Mode", selection: $modeValue) { ForEach(PromptMode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) } }.pickerStyle(.segmented)
                    HStack { Text("Text size"); Spacer(); Text("\(Int(fontSize)) pt").foregroundStyle(.secondary) }
                    Slider(value: $fontSize, in: 20...64, step: 1).accessibilityLabel("Text size")
                    HStack { Text("Line spacing"); Spacer(); Text("\(Int(lineSpacing)) pt").foregroundStyle(.secondary) }
                    Slider(value: $lineSpacing, in: 0...32, step: 1).accessibilityLabel("Line spacing")
                    if layout == .overlay {
                        Text("Text background opacity")
                        Slider(value: $overlayOpacity, in: 0.2...0.9).accessibilityLabel("Text background opacity")
                    }
                    Toggle("Loop rehearsal", isOn: $loop)
                    if mode == .lines { Toggle("Advance lines automatically", isOn: $autoCues) }
                    Toggle("Mirror text", isOn: $mirror)
                    Toggle("3-second countdown", isOn: $useCountdown)
                }
                Section("Eye contact") { PromptReadingOptions() }
                Section("Keyboard controls") { Text("Space: play/pause text · R: restart · ↑/↓: change pace · ←/→: switch scripts. Works with a connected keyboard or remotes that send these keys. Recording is always started and stopped on screen.").font(.caption).foregroundStyle(.secondary) }
                Section { Text("Overlay keeps your words over the camera preview. Split puts text beside the preview in landscape, or above it in portrait. Camera rehearsal never records or saves video.").font(.caption).foregroundStyle(.secondary) }
            }.navigationTitle("Find your flow").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
        }.tint(HeroStyle.orange).presentationDetents([.medium, .large])
            .onChange(of: modeValue) { _, _ in reset() }
    }
    private func finishPass() {
        if loop { reset(); playing = true } else { playing = false; completed = true }
    }
    private func reset() { playing = false; completed = false; countdown = 0; current = 0; elapsed = 0; restartToken += 1 }
    private func move(_ delta: Int) { current = min(max(0, current + delta), max(0, lines.count - 1)); elapsed = 0; completed = false }
    private func togglePlayback() {
        if playing || countdown > 0 { playing = false; countdown = 0; elapsed = 0 }
        else {
            if completed { reset() }
            if useCountdown { countdown = 3; elapsed = 0 } else { playing = true }
        }
    }
}

import AVFoundation

struct ScrollingPrompt: UIViewRepresentable {
    let text: String
    let fontSize: Double
    let lineSpacing: Double
    let speed: Double
    let playing: Bool
    let restartToken: Int
    var readingWidth: Double = 640
    let onFinish: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UITextView {
        let view = PromptTextView()
        view.isEditable = false
        view.isSelectable = false
        view.backgroundColor = .clear
        view.textColor = .white
        view.showsVerticalScrollIndicator = false
        view.textContainerInset = UIEdgeInsets(top: 30, left: 20, bottom: 200, right: 20)
        view.delegate = context.coordinator
        context.coordinator.view = view
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        if let prompt = view as? PromptTextView { prompt.readingWidth = readingWidth; prompt.setNeedsLayout() }
        if coordinator.text != text || coordinator.fontSize != fontSize || coordinator.spacing != lineSpacing {
            let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = lineSpacing
            view.attributedText = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: fontSize, weight: .medium), .foregroundColor: UIColor.white, .paragraphStyle: paragraph])
            coordinator.text = text; coordinator.fontSize = fontSize; coordinator.spacing = lineSpacing
        }
        if coordinator.token != restartToken {
            coordinator.token = restartToken
            coordinator.motion.reset()
            view.setContentOffset(.zero, animated: false)
        }
        coordinator.speed = speed
        coordinator.words = max(1, text.split(whereSeparator: { $0.isWhitespace }).count)
        coordinator.onFinish = onFinish
        coordinator.setPlaying(playing)
    }
    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) { coordinator.setPlaying(false) }
    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        weak var view: UITextView?
        var text = ""
        var fontSize = 0.0
        var spacing = 12.0
        var speed = 130.0
        var words = 1
        var token = 0
        var onFinish: (() -> Void)?
        var motion = PromptScrollMotion()
        private var displayLink: CADisplayLink?
        private var clockTarget: FrameTarget?
        private var lastDistance = 0.0
        func setPlaying(_ playing: Bool) {
            if playing && displayLink == nil {
                let displayed = view?.contentOffset.y ?? 0
                if abs(displayed - motion.offset) > 1 { motion.reset(to: displayed) }
                else { motion.reset(to: motion.offset) }
                let target = FrameTarget(self)
                let link = CADisplayLink(target: target, selector: #selector(FrameTarget.frame(_:)))
                clockTarget = target; displayLink = link
                link.add(to: .main, forMode: .common)
            } else if !playing {
                displayLink?.invalidate(); displayLink = nil; clockTarget = nil
                // Preserve exact fractional progress across pause/resume.
                motion.reset(to: motion.offset)
            }
        }
        fileprivate func tick(_ link: CADisplayLink) {
            guard let view, view.bounds.height > 0, view.window != nil else { return }
            if view.isDragging || view.isDecelerating {
                motion.reset(to: view.contentOffset.y)
                return
            }
            view.layoutIfNeeded()
            let end = max(0, view.contentSize.height - view.bounds.height)
            if abs(end - lastDistance) > 1 {
                // Layout/rotation changes may alter the available scroll distance.
                motion.reset(to: view.contentOffset.y)
                lastDistance = end
            }
            guard end > 0 else {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { setPlaying(false); onFinish?() }
                return
            }
            let offset = motion.advance(timestamp: link.timestamp, wordsPerMinute: speed, words: words, distance: end)
            view.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            if offset >= end { setPlaying(false); onFinish?() }
        }
        @MainActor private final class FrameTarget: NSObject {
            weak var coordinator: Coordinator?
            init(_ coordinator: Coordinator) { self.coordinator = coordinator }
            @objc func frame(_ link: CADisplayLink) { coordinator?.tick(link) }
        }
    }
}

@MainActor final class PromptTextView: UITextView {
    var readingWidth: Double = 640
    override func layoutSubviews() {
        let margin = max(20, (bounds.width - readingWidth) / 2)
        let inset = UIEdgeInsets(top: 30, left: margin, bottom: max(200, bounds.height - 60), right: margin)
        if textContainerInset != inset { textContainerInset = inset }
        super.layoutSubviews()
    }
}
