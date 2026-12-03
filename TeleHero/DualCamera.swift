import SwiftUI
@preconcurrency import AVFoundation
import CoreImage
import UIKit
import Combine

nonisolated private struct DualCameraError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Session changes, sample delivery, compositing and writer access share one queue.
nonisolated final class DualCaptureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureMultiCamSession()
    private let renderer: AVSampleBufferVideoRenderer
    private let queue = DispatchQueue(label: "TeleHero.dualCapture", qos: .userInitiated)
    private let backOutput = AVCaptureVideoDataOutput()
    private let frontOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var configured = false
    private var audioConfigured = false
    private var frontFrame: CVPixelBuffer?
    private var frontTime = CMTime.invalid
    private var pool: CVPixelBufferPool?
    private var canvas = CGSize(width: 720, height: 1280)
    private var frontIsMain = false
    private var rotationAngle: CGFloat?
    private var sensorRotations: [AVCaptureVideoDataOutput: CGFloat] = [:]
    private var rotationCoordinators: [AVCaptureVideoDataOutput: AVCaptureDevice.RotationCoordinator] = [:]
    private var audioSamples = 0
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var destination: URL?
    private var firstTime: CMTime?
    private var lastVideoTime: CMTime?
    private var stopping = false
    private var onStarted: (@Sendable () -> Void)?
    private var onFinished: (@Sendable (URL?, String?) -> Void)?
    var onFailure: (@Sendable (String) -> Void)?
    var onPreviewReady: (@Sendable () -> Void)?
    private var previewReported = false
    private var observers: [NSObjectProtocol] = []

    init(renderer: AVSampleBufferVideoRenderer) {
        self.renderer = renderer
        super.init()
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    let message = "Dual camera was interrupted. Your take will be finalized if possible. Let the device cool down or close other camera apps, then try again."
                    self.finishOnQueue(warning: message)
                    self.onFailure?(message)
                }
            })
        }
    }
    deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }

    func start(angle: CGFloat) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configure()
                    self.previewReported = false
                    self.orient(angle)
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning, !self.session.isInterrupted else { throw DualCameraError("Both cameras couldn't start. Try single camera or restart the camera.") }
                    c.resume()
                } catch { self.clearSession(); c.resume(throwing: error) }
            }
        }
    }
    private func configure() throws {
        guard !configured else { return }
        guard AVCaptureMultiCamSession.isMultiCamSupported else { throw DualCameraError("This device doesn't support front and back cameras at the same time. Use single camera to record.") }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        try addCamera(position: .back, output: backOutput)
        try addCamera(position: .front, output: frontOutput)
        guard session.hardwareCost <= 1 else { throw DualCameraError("The device cannot run this camera combination. Use single camera instead.") }
        configured = true
    }
    private func addCamera(position: AVCaptureDevice.Position, output: AVCaptureVideoDataOutput) throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let format = device.formats.filter({
                  let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                  return $0.isMultiCamSupported && d.width == 1280 && d.height == 720 &&
                      $0.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 })
              }).first else { throw DualCameraError("A compatible front/back camera format isn't available on this device. Use single camera instead.") }
        try device.lockForConfiguration()
        device.activeFormat = format
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        device.unlockForConfiguration()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw DualCameraError("Couldn't connect both cameras.") }
        session.addInputWithNoConnections(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { throw DualCameraError("Couldn't create both camera feeds.") }
        session.addOutputWithNoConnections(output)
        guard let port = input.ports(for: .video, sourceDeviceType: device.deviceType, sourceDevicePosition: position).first else { throw DualCameraError("A camera feed isn't available.") }
        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(connection) else { throw DualCameraError("Couldn't connect the camera feed.") }
        session.addConnection(connection)
        if connection.isVideoRotationAngleSupported(0) { connection.videoRotationAngle = 0 }
        rotationCoordinators[output] = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        if connection.isVideoMirroringSupported { connection.automaticallyAdjustsVideoMirroring = false; connection.isVideoMirrored = false }
    }
    private func addAudio() throws {
        guard !audioConfigured else { return }
        guard let device = AVCaptureDevice.default(for: .audio) else { throw DualCameraError("No microphone is available.") }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(audioOutput) else { throw DualCameraError("Couldn't connect the microphone.") }
        session.addInput(input)
        session.addOutput(audioOutput)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        audioConfigured = true
    }
    private func orient(_ angle: CGFloat) {
        guard writer == nil, !stopping, rotationAngle != angle else { return }
        rotationAngle = angle
        for output in [backOutput, frontOutput] {
            // Read each sensor's mounting angle without rebuilding its capture pipeline.
            sensorRotations[output] = rotationCoordinators[output]?.videoRotationAngleForHorizonLevelCapture ?? angle
        }
        canvas = angle == 90 || angle == 270 ? CGSize(width: 720, height: 1280) : CGSize(width: 1280, height: 720)
        pool = nil
        // Raw feeds remain valid through rotation. Keep the displayed frame until
        // the next composed frame replaces it, rather than clearing to black.
        renderer.flush()
    }
    func setOrientation(_ angle: CGFloat) { queue.async { self.orient(angle) } }
    func swap() { queue.async { guard self.writer == nil, !self.stopping else { return }; self.frontIsMain.toggle() } }

    func record(to url: URL, started: @escaping @Sendable () -> Void, finished: @escaping @Sendable (URL?, String?) -> Void) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.writer == nil, !self.stopping, self.session.isRunning, !self.session.isInterrupted else { throw DualCameraError("Both cameras must be running before recording.") }
                    guard self.frontFrame != nil else { throw DualCameraError("Waiting for the front camera. Try recording again in a moment.") }
                    try self.addAudio()
                    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
                    let video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(self.canvas.width), AVVideoHeightKey: Int(self.canvas.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000, AVVideoExpectedSourceFrameRateKey: 30]])
                    video.expectsMediaDataInRealTime = true
                    let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000])
                    audio.expectsMediaDataInRealTime = true
                    guard writer.canAdd(video), writer.canAdd(audio) else { throw DualCameraError("Couldn't prepare dual-camera video and audio.") }
                    writer.add(video); writer.add(audio)
                    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: self.pixelAttributes)
                    guard writer.startWriting() else { throw writer.error ?? DualCameraError("Couldn't start the video file.") }
                    self.writer = writer; self.videoInput = video; self.audioInput = audio; self.adaptor = adaptor
                    self.destination = url; self.firstTime = nil; self.lastVideoTime = nil
                    self.onStarted = started; self.onFinished = finished
                    self.queue.asyncAfter(deadline: .now() + 4) { [weak engine = self] in
                        guard let engine, engine.destination == url, engine.firstTime == nil else { return }
                        engine.fail("Both camera feeds did not arrive in time. Please try again.")
                    }
                    c.resume()
                } catch { c.resume(throwing: error) }
            }
        }
    }
    private var pixelAttributes: [String: Any] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
         kCVPixelBufferWidthKey as String: Int(canvas.width), kCVPixelBufferHeightKey as String: Int(canvas.height),
         kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard CMSampleBufferDataIsReady(sampleBuffer), !stopping else { return }
        if let writer, writer.status == .failed { fail(writer.error?.localizedDescription ?? "Video writing failed. Check available device storage."); return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if output === audioOutput {
            if let writer, writer.status == .writing, let firstTime, time >= firstTime, audioInput?.isReadyForMoreMediaData == true {
                if audioInput?.append(sampleBuffer) == true { audioSamples += 1 }
                else { fail(writer.error?.localizedDescription ?? "Couldn't write microphone audio.") }
            }
            return
        }
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if output === frontOutput { frontFrame = pixels; frontTime = time; return }
        guard let frontFrame, frontTime.isValid, abs(CMTimeGetSeconds(time - frontTime)) < 0.5 else {
            if firstTime != nil {
                let message = "A camera feed stopped. The captured portion is being saved to My takes. Let the device cool down, then try again."
                finishOnQueue(warning: message)
                onFailure?(message)
            }
            return
        }
        autoreleasepool {
            if pool == nil { CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey as String: 3] as CFDictionary, pixelAttributes as CFDictionary, &pool) }
            guard let pool else { return }
            var target: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, [kCVPixelBufferPoolAllocationThresholdKey as String: 6] as CFDictionary, &target) == kCVReturnSuccess, let target else { return }
            let rear = DualCameraLayout.rotate(CIImage(cvPixelBuffer: pixels), clockwiseDegrees: sensorRotations[backOutput] ?? 0)
            let selfie = DualCameraLayout.rotate(CIImage(cvPixelBuffer: frontFrame), clockwiseDegrees: sensorRotations[frontOutput] ?? 0)
            let image = DualCameraLayout.frame(back: rear, front: selfie, canvas: canvas, frontIsMain: frontIsMain)
            context.render(image, to: target, bounds: CGRect(origin: .zero, size: canvas), colorSpace: CGColorSpaceCreateDeviceRGB())
            if let writer, writer.status == .writing, videoInput?.isReadyForMoreMediaData == true {
                if firstTime == nil { writer.startSession(atSourceTime: time) }
                guard lastVideoTime == nil || time > lastVideoTime! else { return }
                if adaptor?.append(target, withPresentationTime: time) == true {
                    if firstTime == nil { firstTime = time; onStarted?(); onStarted = nil }
                    lastVideoTime = time
                } else { fail(writer.error?.localizedDescription ?? "Couldn't write the dual-camera video.") }
            }
            if renderer.status == .failed { renderer.flush() }
            if renderer.isReadyForMoreMediaData {
                var description: CMVideoFormatDescription?
                CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: target, formatDescriptionOut: &description)
                var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
                var sample: CMSampleBuffer?
                if let description, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: target, formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample {
                    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
                        let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
                        CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
                    }
                    renderer.enqueue(sample)
                    if !previewReported { previewReported = true; onPreviewReady?() }
                }
            }
        }
    }
    private func fail(_ text: String) {
        guard let writer else { return }
        writer.cancelWriting()
        let url = destination; let callback = onFinished
        resetWriter()
        if let url { try? FileManager.default.removeItem(at: url) }
        callback?(nil, text)
    }
    func finish() { queue.async { self.finishOnQueue() } }
    func cancelFinalization() { queue.async { self.fail("The system ended the time available to save this take. Please try a shorter recording.") } }
    private func finishOnQueue(warning: String? = nil) {
        guard let writer, !stopping else { return }
        guard firstTime != nil else { fail("No video frames were recorded. Please try again."); return }
        guard audioSamples > 0 else { fail("No microphone audio was captured. Please try recording again."); return }
        stopping = true
        videoInput?.markAsFinished(); audioInput?.markAsFinished()
        let url = destination; let callback = onFinished
        writer.finishWriting { [weak self] in
            guard let self else { return }
            self.queue.async {
                guard let writer = self.writer else { return }
                let success = writer.status == .completed
                let error = writer.error?.localizedDescription
                self.resetWriter()
                if !success, let url { try? FileManager.default.removeItem(at: url) }
                callback?(success ? url : nil, success ? warning : error ?? "Couldn't finish the dual-camera recording.")
            }
        }
    }
    private func resetWriter() {
        writer = nil; videoInput = nil; audioInput = nil; adaptor = nil; destination = nil
        firstTime = nil; lastVideoTime = nil; audioSamples = 0; stopping = false; onStarted = nil; onFinished = nil
    }
    func stop() { queue.async { self.finishOnQueue(); if self.session.isRunning { self.session.stopRunning() }; self.frontFrame = nil } }
    func waitUntilStopped() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in queue.async { c.resume() } }
    }
    private func clearSession() {
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        for connection in session.connections { session.removeConnection(connection) }
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        session.commitConfiguration()
        configured = false; audioConfigured = false; frontFrame = nil; rotationAngle = nil; rotationCoordinators.removeAll(); sensorRotations.removeAll()
    }
}

@MainActor final class DualCamera: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var previewing = false
    @Published private(set) var preparing = false
    @Published private(set) var recording = false
    @Published private(set) var finishing = false
    @Published var message: String?
    var onRecorded: ((URL) -> Void)?
    let displayLayer = AVSampleBufferDisplayLayer()
    let engine: DualCaptureEngine
    private var revision = 0
    private var requested = false
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private func protectFinalization() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save dual-camera take") { [weak self] in
            Task { @MainActor [weak self] in self?.engine.cancelFinalization(); self?.endFinalization() }
        }
    }
    private func endFinalization() {
        if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask); backgroundTask = .invalid }
    }
    static var supported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        AVCaptureMultiCamSession.isMultiCamSupported
        #endif
    }
    init() {
        displayLayer.videoGravity = .resizeAspect
        engine = DualCaptureEngine(renderer: displayLayer.sampleBufferRenderer)
        engine.onPreviewReady = { [weak self] in Task { @MainActor [weak self] in
            guard let self, self.requested else { return }; self.previewing = true
        } }
        engine.onFailure = { [weak self] text in Task { @MainActor [weak self] in self?.ready = false; self?.message = text } }
    }
    func start() async {
        guard !preparing, !recording, !finishing else { return }
        requested = true; revision += 1; let token = revision
        message = nil; ready = false; previewing = false
        guard Self.supported else { message = "Front + back recording requires a device with simultaneous multi-camera support. Single camera is still available."; return }
        guard await permission(.video), requested, revision == token else { if requested { message = "Enable Camera for TeleHero in Settings." }; return }
        do { try await engine.start(angle: Self.angle); guard requested, token == revision else { return }; ready = true }
        catch { if requested, token == revision { message = error.localizedDescription } }
    }
    func record(to url: URL) async {
        guard ready, !preparing, !recording, !finishing else { return }
        preparing = true; message = nil; let token = revision
        let allowed = await permission(.audio)
        guard requested, token == revision else { preparing = false; finishing = false; endFinalization(); return }
        guard allowed else { preparing = false; message = "Enable Microphone for TeleHero in Settings."; return }
        engine.setOrientation(Self.angle)
        do {
            try await engine.record(to: url, started: { [weak self] in Task { @MainActor [weak self] in
                guard let self, self.requested, token == self.revision else { return }
                self.preparing = false; self.recording = true
            } }, finished: { [weak self] url, error in Task { @MainActor [weak self] in
                guard let self else { return }
                self.endFinalization()
                self.message = error; self.preparing = false; self.finishing = false; self.recording = false
                if let url { self.onRecorded?(url) }
            } })
        } catch { preparing = false; finishing = false; endFinalization(); message = error.localizedDescription }
    }
    func finish() { guard recording || preparing else { return }; finishing = true; protectFinalization(); engine.finish() }
    func stop() { requested = false; revision += 1; ready = false; previewing = false; if recording || preparing { finishing = true; protectFinalization() }; engine.stop() }
    func rotate() { if !recording && !preparing && !finishing { engine.setOrientation(Self.angle) } }
    func swap() { if !recording && !preparing && !finishing { engine.swap() } }
    private func permission(_ media: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: media)
        default: return false
        }
    }
    private static var angle: CGFloat {
        let orientation = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first(where: { $0.activationState == .foregroundActive })?.interfaceOrientation ?? .portrait
        switch orientation { case .landscapeLeft: return 0; case .landscapeRight: return 180; case .portraitUpsideDown: return 270; default: return 90 }
    }
}

struct DualCameraPreview: UIViewRepresentable {
    let camera: DualCamera
    final class Surface: UIView {
        var videoLayer: AVSampleBufferDisplayLayer?
        override func layoutSubviews() { super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true); videoLayer?.frame = bounds; CATransaction.commit() }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface(); view.backgroundColor = .black
        view.videoLayer = camera.displayLayer
        view.layer.addSublayer(camera.displayLayer)
        return view
    }
    func updateUIView(_ view: Surface, context: Context) { view.setNeedsLayout() }
    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        // A replacement surface may already own the shared layer during layout changes.
        if view.videoLayer?.superlayer === view.layer { view.videoLayer?.removeFromSuperlayer() }
        view.videoLayer = nil
    }
}
