import SwiftUI
@preconcurrency import AVFoundation
import UIKit
import Combine
import OSLog

/// Only this serial queue mutates or starts/stops the capture session.
nonisolated private final class CaptureEngine: @unchecked Sendable {
    let session = AVCaptureSession()
    let movie = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "TeleHero.capture", qos: .userInitiated)
    private var configured = false
    private var audioConfigured = false
    private let log = Logger(subsystem: "com.adebayosotannde.TeleHero", category: "Capture")

    func start() async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try self.configureVideo()
                    if !self.session.isRunning { self.session.startRunning() }
                    self.log.info("Camera start: running=\(self.session.isRunning), interrupted=\(self.session.isInterrupted)")
                    continuation.resume(returning: self.session.isRunning && !self.session.isInterrupted)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
    private func configureVideo() throws {
        guard !configured else { return }
        #if targetEnvironment(simulator)
        throw CaptureFailure("Live camera capture isn't available in the iOS Simulator. Run TeleHero on a physical iPhone or iPad.")
        #else
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) ?? AVCaptureDevice.default(for: .video) else { throw CaptureFailure("No camera is available on this device.") }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        guard session.canAddInput(input) else { throw CaptureFailure("Couldn't connect the camera. Close other camera apps and try again.") }
        session.addInput(input)
        guard session.canAddOutput(movie) else {
            session.removeInput(input)
            throw CaptureFailure("The device couldn't create a video recording output.")
        }
        session.addOutput(movie)
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        configured = true
        log.info("Configured camera: \(device.localizedName, privacy: .public)")
        #endif
    }
    func zoomState() async -> (minimum: Double, maximum: Double, current: Double) {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let device = self.videoDevice else { continuation.resume(returning: (1, 1, 1)); return }
                continuation.resume(returning: (Double(device.minAvailableVideoZoomFactor), Double(device.maxAvailableVideoZoomFactor), Double(device.videoZoomFactor)))
            }
        }
    }
    private var videoDevice: AVCaptureDevice? {
        session.inputs.compactMap { $0 as? AVCaptureDeviceInput }.first(where: { $0.device.hasMediaType(.video) })?.device
    }
    func setZoom(_ factor: Double, completion: @escaping @Sendable (String?) -> Void) {
        queue.async {
            guard factor.isFinite, let device = self.videoDevice else { completion("Camera zoom isn't available."); return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let target = min(device.maxAvailableVideoZoomFactor, max(device.minAvailableVideoZoomFactor, CGFloat(factor)))
                device.cancelVideoZoomRamp()
                device.ramp(toVideoZoomFactor: target, withRate: 8)
                completion(nil)
            } catch { completion("Couldn't change zoom: \(error.localizedDescription)") }
        }
    }
    func record(to url: URL, angle: CGFloat, delegate: AVCaptureFileOutputRecordingDelegate) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.session.isRunning && !self.session.isInterrupted else { throw CaptureFailure("The camera isn't running. Try the camera again before recording.") }
                    guard !self.movie.isRecording else { throw CaptureFailure("A recording is already in progress.") }
                    if !self.audioConfigured {
                        guard let device = AVCaptureDevice.default(for: .audio) else { throw CaptureFailure("No microphone is available.") }
                        let input = try AVCaptureDeviceInput(device: device)
                        self.session.beginConfiguration()
                        if self.session.canAddInput(input) {
                            self.session.addInput(input)
                            self.audioConfigured = true
                            self.session.commitConfiguration()
                        } else {
                            self.session.commitConfiguration()
                            throw CaptureFailure("Couldn't connect the microphone. Close other audio apps and try again.")
                        }
                    }
                    guard let connection = self.movie.connection(with: .video), connection.isEnabled else { throw CaptureFailure("The video connection isn't available.") }
                    guard connection.isVideoRotationAngleSupported(angle) else { throw CaptureFailure("The camera cannot record at the current rotation. Hold the device upright and try again.") }
                    connection.videoRotationAngle = angle
                    if connection.isVideoMirroringSupported { connection.isVideoMirrored = false }
                    self.movie.startRecording(to: url, recordingDelegate: delegate)
                    self.log.info("Requested video recording")
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
    func finish() { queue.async { if self.movie.isRecording { self.movie.stopRecording() } } }
    func stop() {
        queue.async {
            if self.movie.isRecording { self.movie.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
            self.log.info("Camera stopped")
        }
    }
    func waitUntilStopped() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in queue.async { c.resume() } }
    }
    func rebuild() async throws -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                if self.session.isRunning { self.session.stopRunning() }
                self.session.beginConfiguration()
                for input in self.session.inputs { self.session.removeInput(input) }
                for output in self.session.outputs { self.session.removeOutput(output) }
                self.session.commitConfiguration()
                self.configured = false; self.audioConfigured = false
                continuation.resume()
            }
        }
        return try await start()
    }
}
nonisolated private struct CaptureFailure: LocalizedError {
    let description: String
    init(_ description: String) { self.description = description }
    var errorDescription: String? { description }
}

@MainActor final class RehearsalCamera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    @Published var ready = false
    @Published var previewing = false
    @Published private(set) var zoomFactor = 1.0
    @Published private(set) var minimumZoom = 1.0
    @Published private(set) var maximumZoom = 1.0
    @Published var recording = false
    @Published var finishing = false
    @Published var preparing = false
    @Published var message: String?
    var onRecorded: ((URL) -> Void)?
    private let engine = CaptureEngine()
    var session: AVCaptureSession { engine.session }
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationDeviceID: String?
    private var requested = false
    private var revision = 0
    private var starting: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()
    private let log = Logger(subsystem: "com.adebayosotannde.TeleHero", category: "CameraState")

    override init() {
        super.init()
        NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: session).sink { [weak self] notification in
            let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
            let reset = error?.code == .mediaServicesWereReset
            let description = error.map { "\($0.localizedDescription) (AVFoundation \($0.errorCode))" } ?? "The camera service stopped unexpectedly."
            Task { @MainActor [weak self] in await self?.handleRuntimeError(description, reset: reset) }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: session).sink { [weak self] notification in
            let raw = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            Task { @MainActor [weak self] in
                guard let self, self.requested else { return }
                self.ready = false
                switch raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)) {
                case .videoDeviceInUseByAnotherClient: self.message = "Another app is using the camera. Close it, then try again."
                case .audioDeviceInUseByAnotherClient: self.message = "Another app is using the microphone. End the call or recording, then try again."
                case .videoDeviceNotAvailableWithMultipleForegroundApps: self.message = "The camera isn't available in this iPad window configuration. Open TeleHero full screen, then try again."
                case .videoDeviceNotAvailableDueToSystemPressure: self.message = "The device paused its camera to reduce system load. Let it cool down, then try again."
                default: self.message = "The system interrupted the camera. Return to TeleHero and try again."
                }
                self.log.error("Camera interrupted: \(raw ?? -1)")
            }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification, object: session).sink { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.requested, !self.recording, !self.preparing else { return }
                await self.start()
            }
        }.store(in: &subscriptions)
    }
    func start() async {
        if let starting { await starting.value; return }
        requested = true; message = nil
        let token = revision
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            let allowed = await Self.permission(.video)
            guard self.requested, token == self.revision, !Task.isCancelled else { return }
            guard allowed else { self.ready = false; self.message = "Camera access is off. Enable Camera for TeleHero in Settings."; return }
            do {
                let running = try await self.engine.start()
                guard self.requested, token == self.revision else { return }
                self.ready = running
                if running {
                    self.configureRotation()
                    let zoom = await self.engine.zoomState()
                    guard self.requested, token == self.revision else { return }
                    self.minimumZoom = zoom.minimum; self.maximumZoom = zoom.maximum; self.zoomFactor = zoom.current
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--zoom-check") {
                        self.setZoom(min(2, zoom.maximum))
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .seconds(2))
                            guard let self, self.requested, self.ready, !self.recording else { return }
                            self.setZoom(self.minimumZoom)
                        }
                    }
                    #endif
                }
                #if DEBUG
                print("[TeleHero Camera] startup running=\(running) interrupted=\(self.session.isInterrupted)")
                #endif
                if !running { self.message = "The camera couldn't start or is interrupted. Try again, or open TeleHero full screen on iPad." }
            } catch {
                guard token == self.revision else { return }
                self.ready = false; self.message = error.localizedDescription
                #if DEBUG
                print("[TeleHero Camera] startup failed: \(error.localizedDescription)")
                #endif
                self.log.error("Camera start failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        starting = task
        await task.value
        if token == revision { starting = nil }
    }
    func stop() {
        requested = false; revision += 1
        starting?.cancel(); starting = nil
        ready = false
        if recording { finishing = true }
        engine.stop()
    }
    func waitUntilStopped() async { await engine.waitUntilStopped() }
    func record(to url: URL) async {
        guard !recording, !finishing, !preparing, !Task.isCancelled else { return }
        preparing = true; message = nil
        let token = revision
        let allowed = await Self.permission(.audio)
        guard token == revision, !Task.isCancelled else { preparing = false; return }
        guard allowed else { preparing = false; message = "Microphone access is off. Enable Microphone for TeleHero in Settings."; return }
        if !ready { await start() }
        guard ready, token == revision, !Task.isCancelled else { preparing = false; return }
        configureRotation()
        guard let rotationCoordinator else { preparing = false; message = "Camera orientation is not ready. Try the camera again."; return }
        let angle = rotationCoordinator.videoRotationAngleForHorizonLevelCapture
        #if DEBUG
        print("[TeleHero Camera] recording rotation=\(angle)")
        #endif
        do { try await engine.record(to: url, angle: angle, delegate: self) }
        catch { preparing = false; message = error.localizedDescription }
    }
    func setZoom(_ factor: Double) {
        guard ready, factor.isFinite else { return }
        let target = min(maximumZoom, max(minimumZoom, factor))
        zoomFactor = target
        engine.setZoom(target) { [weak self] error in
            if let error { Task { @MainActor [weak self] in
                guard let self else { return }
                self.message = error
                let zoom = await self.engine.zoomState()
                self.zoomFactor = zoom.current
            } }
        }
    }
    private func configureRotation() {
        guard let device = session.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first(where: { $0.device.hasMediaType(.video) })?.device else { return }
        if rotationDeviceID != device.uniqueID || rotationCoordinator == nil {
            rotationCoordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            rotationDeviceID = device.uniqueID
        }
    }
    func finishRecording() { guard recording else { return }; finishing = true; engine.finish() }
    private static func permission(_ media: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: media)
        default: return false
        }
    }
    private func handleRuntimeError(_ description: String, reset: Bool) async {
        guard requested else { return }
        ready = false; message = description
        log.error("Runtime capture error: \(description, privacy: .public)")
        if reset && !recording && !preparing {
            let token = revision
            do {
                let running = try await engine.rebuild()
                guard requested, revision == token else { return }
                ready = running
                if running { rotationCoordinator = nil; configureRotation(); message = nil }
            } catch { message = error.localizedDescription }
        }
    }
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        Task { @MainActor in
            preparing = false; recording = true
            if !requested { finishing = true; engine.finish() }
            log.info("Video recording started")
        }
    }
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        let success = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        let description = error?.localizedDescription
        Task { @MainActor in
            preparing = false; recording = false; finishing = false
            if success { message = nil; onRecorded?(url); log.info("Video recording finished") }
            else { message = description ?? "The video couldn't be saved."; log.error("Video failed: \(description ?? "Unknown error", privacy: .public)") }
        }
    }
}

// A concrete view and explicit fitting size keep SwiftUI from collapsing the
// preview when the stage moves between portrait and landscape containers.
final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var previewObservation: NSKeyValueObservation?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var rotationDeviceID: String?
    var onPreviewChange: ((Bool) -> Void)?
    var onZoomChange: ((Double) -> Void)?
    private var pinchStartZoom = 1.0
    #if DEBUG
    private var zoomObservation: NSKeyValueObservation?
    private var observedMaximumZoom = 1.0
    private var observedMinimumZoom = Double.greatestFiniteMagnitude
    #endif
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.cancelsTouchesInView = false
        addGestureRecognizer(pinch)
        previewObservation = previewLayer.observe(\.isPreviewing, options: [.initial, .new]) { [weak self] layer, _ in
            let previewing = layer.isPreviewing
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onPreviewChange?(previewing)
                self.reportPreview()
            }
        }
    }
    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard let device = previewLayer.session?.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first(where: { $0.device.hasMediaType(.video) })?.device else { return }
        if gesture.state == .began { pinchStartZoom = Double(device.videoZoomFactor) }
        if gesture.state == .began || gesture.state == .changed { onZoomChange?(pinchStartZoom * Double(gesture.scale)) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func bind(_ session: AVCaptureSession, active: Bool, fill: Bool) {
        previewLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        if active {
            if previewLayer.session !== session || previewLayer.connection == nil {
                previewLayer.session = nil
                previewLayer.session = session
            }
            configureRotation(session)
        } else if previewLayer.session != nil {
            rotationObservation = nil; rotationCoordinator = nil; rotationDeviceID = nil
            previewLayer.session = nil
        }
        applyPreviewRotation()
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        CATransaction.commit()
        applyPreviewRotation()
        reportPreview()
    }
    private func configureRotation(_ session: AVCaptureSession) {
        guard let device = session.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first(where: { $0.device.hasMediaType(.video) })?.device else { return }
        guard rotationDeviceID != device.uniqueID || rotationCoordinator == nil else { return }
        rotationObservation = nil
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator; rotationDeviceID = device.uniqueID
        #if DEBUG
        zoomObservation = device.observe(\.videoZoomFactor, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.reportPreview() }
        }
        #endif
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.applyPreviewRotation() }
        }
    }
    private func applyPreviewRotation() {
        guard let connection = previewLayer.connection, let coordinator = rotationCoordinator else { return }
        let angle = coordinator.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle { connection.videoRotationAngle = angle }
        if connection.isVideoMirroringSupported { connection.automaticallyAdjustsVideoMirroring = false; connection.isVideoMirrored = true }
        reportPreview()
    }
    private func reportPreview() {
        #if DEBUG
        let actualZoom = Double(rotationCoordinator?.device?.videoZoomFactor ?? 1)
        observedMaximumZoom = max(observedMaximumZoom, actualZoom)
        observedMinimumZoom = min(observedMinimumZoom, actualZoom)
        let report: [String: Any] = [
            "running": previewLayer.session?.isRunning ?? false,
            "previewing": previewLayer.isPreviewing,
            "connectionActive": previewLayer.connection?.isActive ?? false,
            "width": bounds.width, "height": bounds.height,
            "attachedToWindow": window != nil,
            "previewRotation": previewLayer.connection?.videoRotationAngle ?? -1,
            "expectedPreviewRotation": rotationCoordinator?.videoRotationAngleForHorizonLevelPreview ?? -1,
            "captureRotation": rotationCoordinator?.videoRotationAngleForHorizonLevelCapture ?? -1,
            "actualZoom": actualZoom,
            "observedMaximumZoom": observedMaximumZoom,
            "observedMinimumZoom": observedMinimumZoom,
            "minimumZoom": rotationCoordinator?.device?.minAvailableVideoZoomFactor ?? -1,
            "maximumZoom": rotationCoordinator?.device?.maxAvailableVideoZoomFactor ?? -1
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]),
           let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? data.write(to: directory.appendingPathComponent("camera-diagnostic.json"), options: .atomic)
        }
        #endif
    }
}
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var aspectFill = true
    var active = true
    var onPreviewChange: ((Bool) -> Void)? = nil
    var onZoomChange: ((Double) -> Void)? = nil
    func makeUIView(context: Context) -> CameraSurface {
        let view = CameraSurface(frame: .zero)
        view.onPreviewChange = onPreviewChange
        view.onZoomChange = onZoomChange
        view.bind(session, active: active, fill: aspectFill)
        return view
    }
    func updateUIView(_ view: CameraSurface, context: Context) {
        view.onPreviewChange = onPreviewChange
        view.onZoomChange = onZoomChange
        view.bind(session, active: active, fill: aspectFill)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CameraSurface, context: Context) -> CGSize? {
        CGSize(width: max(1, proposal.width ?? 320), height: max(1, proposal.height ?? 480))
    }
    static func dismantleUIView(_ view: CameraSurface, coordinator: ()) {
        view.onPreviewChange = nil
        view.onZoomChange = nil
        view.previewLayer.session = nil
    }
}
