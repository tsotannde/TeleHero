# Front + back camera recording

Implemented November 26, 2026 in Recording Studio → Single / Both selector.

- Single camera remains the default.
- Front + back uses `AVCaptureMultiCamSession` with explicit video connections.
- Runtime support and compatible 1280×720, 30 fps multi-camera formats are checked.
- The rear camera fills a 720p canvas; the front camera is a bottom-right inset.
- Swap views exchanges the main camera and inset before recording.
- The selfie feed is mirrored in both preview and recording.
- A shared Core Image compositor supplies the live preview and H.264 movie writer.
- Microphone audio is written as AAC. Completed movies go through the existing
  My takes storage callback. Failed/empty files are removed.
- Orientation and layout lock for each take. Each sensor uses its own rotation
  coordinator to account for different camera mounting orientations on iPads.
- Switching modes waits for the previous session to stop, and is disabled during
  countdown, recording, preparation, and finalization. Dual mode has fixed zoom.
- Interruption, unsupported hardware/format, microphone denial, and write failures
  have user-visible error paths. A missing second feed cannot silently produce a
  single-camera recording. Preview buffering is bounded and drops frames when busy.

## Verified

- Unsigned iOS Simulator build (arm64 and x86_64).
- Unsigned generic iOS Release build.
- `bash Checks/run-dual-camera-checks.sh`: actual portrait and landscape
  compositions, inset bounds, rear-camera fill, selfie mirroring, swapped views,
  H.264 encoding, and pixel assertions on decoded movies.
- Launched the app's recording screen on the isolated TeleHero QA iPhone
  simulator; the process remained running. This is not a live camera test.

## Still needs physical-device validation

The simulator cannot supply simultaneous camera capture. The inline selector was checked in the simulator in portrait and landscape.
Live capture is unavailable in the simulator.
Live preview, microphone synchronization, actual sensor orientation (including
landscape-camera iPads), camera permission prompts, repeated mode changes,
background/foreground interruptions, low storage, and sustained thermal load need
validation on supported physical iPhones and iPads before App Store release.

Reference: https://developer.apple.com/documentation/avfoundation/avmulticampip-capturing-from-multiple-cameras

## Rotation correction

The studio uses AnyLayout to preserve preview identity between portrait and
landscape. A dismantled dual preview only detaches the shared video layer if it
still owns that layer. Dual video connections remain at zero rotation while
capturing; per-sensor image rotation happens in the compositor instead of
reconfiguring the live capture connections. Orientation remains locked while
writing a take. Repeated 0/90/180/270-degree software rotations and decoded movies
are covered by the dual-camera checks. Physical camera continuity during rotation
remains a required device check.
