import SwiftUI
import AVFoundation
import Combine

struct RecordingStudio: View {
    @StateObject private var queue: ScriptQueue
    let library: [Script]
    private var script: Script { queue.current }
    @State private var showQueue = false
    @State private var wideQueue = false
    init(script: Script, takes: TakeStore, library: [Script] = [], queue: ScriptQueue? = nil) {
        self.takes = takes; self.library = library
        _queue = StateObject(wrappedValue: queue ?? ScriptQueue(script: script))
    }
    @ObservedObject var takes: TakeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = RehearsalCamera()
    @StateObject private var dualCamera = DualCamera()
    @State private var dualMode = false
    @State private var switchingCamera = false
    @State private var studioActive = true
    private var cameraReady: Bool { !switchingCamera && (dualMode ? dualCamera.ready : camera.ready) }
    private var isRecording: Bool { dualMode ? dualCamera.recording : camera.recording }
    private var isPreparing: Bool { switchingCamera || (dualMode ? dualCamera.preparing : camera.preparing) }
    private var isFinishing: Bool { dualMode ? dualCamera.finishing : camera.finishing }
    private var cameraMessage: String? { dualMode ? dualCamera.message : camera.message }
    private func startCamera() async { if dualMode { await dualCamera.start() } else { await camera.start() } }
    private func stopCamera() { camera.stop(); dualCamera.stop() }
    private func finishTake() { if dualMode { dualCamera.finish() } else { camera.finishRecording() } }
    private func recordTake(to url: URL) async {
        if dualMode { await dualCamera.record(to: url) } else { await camera.record(to: url) }
    }
    private func switchCameraMode(to enabled: Bool) async {
        guard enabled != dualMode, (!enabled || DualCamera.supported), countdown == 0, !isRecording, !isPreparing, !isFinishing else { return }
        switchingCamera = true
        defer { switchingCamera = false }
        if dualMode {
            dualCamera.stop(); await dualCamera.engine.waitUntilStopped()
            guard studioActive, scenePhase == .active else { return }
            dualMode = false; await camera.start()
        } else {
            camera.stop(); await camera.waitUntilStopped()
            guard studioActive, scenePhase == .active else { return }
            dualMode = true; await dualCamera.start()
        }
        if !studioActive || scenePhase != .active { stopCamera() }
    }
    @AppStorage("heroSpeed") private var speed = 130.0
    @AppStorage("heroFontSize") private var fontSize = 32.0
    @AppStorage("heroSpacing") private var spacing = 12.0
    @AppStorage("heroReadingWidth") private var readingWidth = 640.0
    @AppStorage("heroGuide") private var guide = false
    @State private var readingSettings = false
    @State private var scrolling = false
    @State private var restart = 0
    @State private var seconds = 0
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var showGrid = false
    @State private var closeConfirmation = false
    @State private var closeAfterSave = false
    @State private var saved = false
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        GeometryReader { geometry in
            let sideControls = geometry.size.width > 950 || (geometry.size.width > geometry.size.height && geometry.size.height < 600)
            VStack(spacing: 12) {
                studioHeader
                QueueTransport(queue: queue) { showQueue.toggle() }
                let studioLayout = sideControls
                    ? AnyLayout(HStackLayout(spacing: 20))
                    : AnyLayout(VStackLayout(spacing: 12))
                studioLayout {
                    stage
                    VStack(spacing: 12) {
                        if showQueue && wideQueue { ScriptQueuePanel(queue: queue, library: library).frame(maxHeight: .infinity) }
                        cameraModeControls
                        if sideControls { ScrollView { controls } } else { controls }
                        recordControl
                    }.frame(width: sideControls ? 300 : nil)
                }
            }.padding(geometry.size.width > 700 ? 24 : 16)
                .onChange(of: geometry.size.width, initial: true) { _, width in wideQueue = width >= 950 }
                .onChange(of: geometry.size) { _, _ in if dualMode { dualCamera.rotate() } }
        }.foregroundStyle(.white).background(Color(red: 0.07, green: 0.10, blue: 0.09)).tint(HeroStyle.orange).preferredColorScheme(.dark)
            .background {
                PromptKeyboardControls(enabled: !showQueue && !readingSettings && countdown == 0 && !isFinishing && !isPreparing, playPause: { scrolling.toggle() }, restart: { scrolling = false; restart += 1 }, previous: { queue.step(-1) }, next: { queue.step(1) }, slower: { speed = max(10, speed - 5) }, faster: { speed = min(260, speed + 5) }).frame(width: 0, height: 0).clipped()
            }
            .sheet(isPresented: $readingSettings) {
                NavigationStack { Form {
                    Section("Reading") {
                        HStack { Text("Text size"); Spacer(); Text("\(Int(fontSize)) pt") }
                        Slider(value: $fontSize, in: 20...64, step: 1).accessibilityLabel("Recording text size")
                        HStack { Text("Line spacing"); Spacer(); Text("\(Int(spacing)) pt") }
                        Slider(value: $spacing, in: 0...32, step: 1).accessibilityLabel("Recording line spacing")
                        PromptReadingOptions()
                    }
                    Section("Keyboard controls") { Text("Space: play/pause text · R: restart · ↑/↓: pace · ←/→: scripts. These keys control text, never the recording.").font(.caption) }
                }.navigationTitle("Reading setup").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { readingSettings = false } } } }.presentationDetents([.medium, .large])
            }
            .task {
                await startCamera()
            }
            .sheet(isPresented: Binding(get: { showQueue && !wideQueue }, set: { showQueue = $0 })) {
                NavigationStack { ScriptQueuePanel(queue: queue, library: library).navigationTitle("Script queue").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showQueue = false } } } }.presentationDetents([.medium, .large])
            }
            .onChange(of: queue.currentID) { _, _ in cancelCountdown(); scrolling = false; restart += 1 }
            .onChange(of: isRecording) { wasRecording, isRecording in
                if isRecording { scrolling = true; seconds = 0 }
                if wasRecording && !isRecording {
                    scrolling = false; saved = cameraMessage == nil
                    if closeAfterSave && saved { dismiss() }
                }
            }
            .onAppear { studioActive = true; UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { studioActive = false; cancelCountdown(); stopCamera(); UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { cancelCountdown(); scrolling = false; stopCamera() }
                else if phase == .active && !cameraReady && !isPreparing { Task { await startCamera() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in if dualMode { dualCamera.rotate() } }
            .onReceive(clock) { _ in if isRecording && !isFinishing { seconds += 1 } }
            .alert("Finish this take?", isPresented: $closeConfirmation) {
                Button("Keep recording", role: .cancel) { }
                Button("Save & close") { closeAfterSave = true; finishTake() }
            } message: { Text("Your take will be saved in My takes before leaving the studio.") }
            .alert("Recording needs attention", isPresented: Binding(get: { cameraMessage != nil && cameraReady }, set: { if !$0 { if dualMode { dualCamera.message = nil } else { camera.message = nil } } })) {
                Button("OK") { if dualMode { dualCamera.message = nil } else { camera.message = nil } }
            } message: { Text(cameraMessage ?? "") }
    }
    private var studioHeader: some View {
        HStack(spacing: 12) {
            Button { if isRecording { closeConfirmation = true } else { cancelCountdown(); dismiss() } } label: { Image(systemName: "xmark").frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle()) }.disabled(isPreparing || isFinishing).accessibilityLabel("Close recording studio")
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Circle().fill(isRecording ? .red : HeroStyle.orange).frame(width: 7, height: 7)
                    Text(isRecording ? "RECORDING" : "VIDEO STUDIO").font(.caption.weight(.bold)).tracking(1.4)
                }
                Text(isRecording ? String(format: "%02d:%02d", seconds / 60, seconds % 60) : cameraReady ? ((dualMode ? dualCamera.previewing : camera.previewing) ? "Ready to record" : "Starting live preview…") : cameraMessage != nil ? "Camera unavailable" : "Connecting camera…").font(.caption2).foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
            Button { showGrid.toggle() } label: { Image(systemName: "grid").frame(width: 44, height: 44).foregroundStyle(showGrid ? HeroStyle.orange : .white).background(.white.opacity(0.08), in: Circle()) }.accessibilityLabel("Toggle framing grid")
        }
    }
    private var stage: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Group {
                    if dualMode { DualCameraPreview(camera: dualCamera) }
                    else { CameraPreview(session: camera.session, aspectFill: false, active: cameraReady, onPreviewChange: { camera.previewing = $0 }, onZoomChange: { camera.setZoom($0) }) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showGrid {
                    Path { path in
                        let aspect = geometry.size.width > geometry.size.height ? 16.0 / 9 : 9.0 / 16
                        let width = min(geometry.size.width, geometry.size.height * aspect)
                        let height = width / aspect
                        let left = (geometry.size.width - width) / 2
                        let top = (geometry.size.height - height) / 2
                        for fraction in [1.0 / 3, 2.0 / 3] {
                            path.move(to: CGPoint(x: left + width * fraction, y: top)); path.addLine(to: CGPoint(x: left + width * fraction, y: top + height))
                            path.move(to: CGPoint(x: left, y: top + height * fraction)); path.addLine(to: CGPoint(x: left + width, y: top + height * fraction))
                        }
                    }.stroke(.white.opacity(0.3), lineWidth: 1).allowsHitTesting(false)
                }
                ScrollingPrompt(text: script.text, fontSize: fontSize, lineSpacing: spacing, speed: speed, playing: scrolling, restartToken: restart, readingWidth: readingWidth) { scrolling = false }
                    .overlay(alignment: .topLeading) { if guide { ReadingGuide(fontSize: fontSize) } }
                    .frame(maxWidth: readingWidth + 40).frame(height: max(70, min(220, geometry.size.height * 0.45))).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 18)).padding(12)
                if !cameraReady, let message = cameraMessage {
                    ScrollView {
                        VStack(spacing: 16) {
                            Image(systemName: "video.slash").font(.largeTitle)
                            Text("Camera unavailable").font(.headline)
                            Text(message).font(.subheadline).multilineTextAlignment(.center)
                            #if targetEnvironment(simulator)
                            Text("The iOS Simulator has no live iPhone or iPad camera. Run TeleHero on a physical device to record video.").font(.caption).foregroundStyle(.white.opacity(0.65))
                            #endif
                            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                            Button("Try camera again") { Task { await startCamera() } }
                        }.padding(28).frame(maxWidth: .infinity)
                    }.frame(maxHeight: .infinity).background(.black)
                }
                if countdown > 0 { Text("\(countdown)").font(.system(size: 80, weight: .bold, design: .rounded)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.45)) }
            }.background(.black).clipShape(RoundedRectangle(cornerRadius: 24))
        }
    }
    private var cameraModeControls: some View {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Camera mode", selection: Binding(get: { dualMode }, set: { enabled in
                    Task { await switchCameraMode(to: enabled) }
                })) {
                    Text("Single").tag(false)
                    Text("Both").tag(true).disabled(!DualCamera.supported)
                }.pickerStyle(.segmented)
                    .disabled(isRecording || isPreparing || isFinishing || countdown > 0)
                    .accessibilityLabel("Camera mode")
                if dualMode {
                    HStack {
                        Text("Front + back · 720p").font(.caption).foregroundStyle(.white.opacity(0.65))
                        Spacer()
                        Button { dualCamera.swap() } label: { Label("Swap views", systemImage: "arrow.triangle.2.circlepath.camera") }
                            .font(.caption.weight(.semibold)).frame(minHeight: 44)
                            .disabled(isRecording || isPreparing || isFinishing || countdown > 0)
                    }
                } else if !DualCamera.supported {
                    Text("Both cameras are unavailable on this device.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(12).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            if saved { Label("Take saved to My takes", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
            Button { scrolling = false; readingSettings = true } label: { Label("Reading setup", systemImage: "textformat.size").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }.disabled(countdown > 0 || isPreparing || isFinishing)
            if !dualMode { CameraZoomControl(camera: camera) }
            Divider().overlay(.white.opacity(0.1))
            HStack {
                Text("Reading pace").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int(speed)) wpm").font(.caption.monospacedDigit()).foregroundStyle(HeroStyle.orange)
            }
            Slider(value: $speed, in: 10...260, step: 1).accessibilityLabel("Recording scroll speed")
            HStack {
                Button { restart += 1 } label: { Label("Restart text", systemImage: "arrow.counterclockwise").font(.caption).frame(minHeight: 44) }
                Spacer()
                Button { scrolling.toggle() } label: { Label(scrolling ? "Pause text" : "Play text", systemImage: scrolling ? "pause.fill" : "play.fill").font(.caption).frame(minHeight: 44) }
            }
        }.padding(18).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 22))
    }
    private var recordControl: some View {
        VStack(spacing: 10) {
            Button {
                if countdown > 0 { cancelCountdown() }
                else if isRecording { finishTake(); scrolling = false }
                else { beginCountdown() }
            } label: {
                Label(isPreparing ? "Preparing…" : isFinishing ? "Saving…" : countdown > 0 ? "Cancel countdown" : isRecording ? "Stop & save video" : "Record video", systemImage: isRecording ? "stop.fill" : "record.circle")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 18).background(isRecording ? Color.red : HeroStyle.orange, in: RoundedRectangle(cornerRadius: 18))
            }.disabled(!cameraReady || isFinishing || isPreparing).opacity(cameraReady ? 1 : 0.45)
            Text(isRecording ? "Orientation is set for this take. Stop and start a new take to change between portrait and landscape." : "Video includes camera and microphone. Hold your device in the orientation you want before the countdown ends.").font(.caption2).foregroundStyle(.white.opacity(0.5))
        }.padding(18).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 22))
    }
    private func cancelCountdown() { countdownTask?.cancel(); countdownTask = nil; countdown = 0 }
    private func beginCountdown() {
        camera.onRecorded = { [takes, title = script.title] url in takes.finish(url: url, title: title) }
        dualCamera.onRecorded = { [takes, title = script.title] url in takes.finish(url: url, title: title) }
        saved = false; seconds = 0; scrolling = false; restart += 1; countdown = 3
        countdownTask = Task { @MainActor in
            do {
                for value in stride(from: 3, through: 1, by: -1) { countdown = value; try await Task.sleep(for: .seconds(1)) }
                countdown = 0
                guard !Task.isCancelled else { return }
                await recordTake(to: takes.newURL())

            } catch { countdown = 0 }
        }
    }
}
