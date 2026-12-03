# Engineering notes

Implementation details and historical verification notes for contributors. These notes are not an App Store release announcement. Commands below run from the repository root. For the project overview and current feature boundaries, start with the [README](../README.md).

Native iPhone and iPad teleprompter, requiring iOS 17 or newer. Open `TeleHero.xcodeproj` in Xcode and run the TeleHero scheme.

## Included

- Script library with local atomic autosave, search, favorites, category filters, recent/alphabetical sorting, duplicate, sharing, and confirmed deletion.
- Four starter templates: introduction, product story, teaching, and social hook.
- Sentence-to-line formatting with undo and target-duration pace calculation.
- Plain-text, PDF, and RTF import; see the later import section for limits.
- Script editor preserving line breaks and a numbered cue preview.
- Rehearsal with continuous scrolling or timed line cues, manual previous/next navigation, countdown, pause, restart, looping, and optional manual-only line advancement.
- Adjustable words per minute, font size, line spacing, mirroring, and camera overlay contrast. Reading preferences persist.
- Text-only, camera overlay, and adaptive split layouts.
- Separate front-camera recording studio with microphone audio, countdown, script scrolling, framing grid, and stop-and-save. Prompt text is not burned into the video. Rehearsal still never records.
- On-device take library, video playback, keeper stars, native sharing, and explicit add-only Photos export.
- Recovery of recorded .mov files missing from the take manifest after an interrupted metadata write.
- App icon and privacy manifest. No analytics or app accounts. Core creative workflows are local; the optional Phone Village directory fetches a public catalog.

Scripts live in the app's Application Support directory. Export text using the share button to keep a separate backup. Deleting the app removes its local script and take libraries. Export videos you want to keep using Share or Save to Photos.

## Checks

The model checks exercise first launch, Unicode and line-break persistence, cue parsing, unique duplicate IDs, editing, and deletion persistence. On macOS with Xcode installed:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library TeleHero/ScriptStore.swift TeleHero/TakeStore.swift Checks/ScriptStoreChecks.swift -o /tmp/TeleHeroChecks
/tmp/TeleHeroChecks
```

## Release work remaining

Recording and export are implemented. In-app purchases are not implemented. Before App Store submission, validate recording, microphone audio, interruptions, orientation, and Photos export on a physical iPhone/iPad, test accessibility and layouts across supported devices, prepare App Store metadata, screenshots, support, and privacy-policy URLs. TeleHero keeps existing tools free. Creator is a planned optional $19.99 USD one-time upgrade for new on-device captions, silence cleanup, and voice-guided scrolling. These tools and StoreKit purchasing are not implemented yet; the app pricing screen marks them as coming soon and does not offer a purchase. 

The checks include legacy script migration, favorite/category persistence, sentence formatting, pace clamping, and take-file metadata/recovery/deletion. Take tests use file fixtures; they do not validate captured media. Recording requires a physical device for end-to-end camera testing.

## Adaptive workspace

The library uses a persistent sidebar at window widths of 760 points and above and a four-tab navigation bar in compact windows. Script cards and templates use adaptive grids. The editor places reading setup beside the script at 900 points and above; smaller windows use a setup sheet and compact action bar. Recording and practice move controls beside the stage in short landscape windows. The original cream/orange logo is used throughout.

Recording is available on script cards and in the editor. Practice is explicitly labeled and includes a Record switch. Capture state, timer, and script playback begin only when AVFoundation reports recording started. The Simulator cannot supply a live device camera; it shows an explicit unavailable state. Actual camera/microphone capture and export still require physical-device verification.

## Camera startup and preview repair

Capture configuration, audio-input changes, recording commands, and session start/stop now run on one serial queue. Temporary scene inactivity (including permission prompts) does not stop capture; entering the background does. Runtime errors and capture interruptions are surfaced, with media-service reset recovery and supported iPad multitasking camera access.

The preview has an explicit SwiftUI fitting size and attaches to the configured session after startup. It reconnects as the stage is recreated. A physical iPad Pro (12.9-inch, 6th generation) check confirmed an attached preview with nonzero bounds, an active connection, and `AVCaptureVideoPreviewLayer.isPreviewing == true`. No media was recorded during that diagnostic. Audio/video recording and Photos export still need end-to-end user verification.

Preview and recording rotation now use AVCaptureDevice.RotationCoordinator rather than hardcoded interface-orientation angles or a global window lookup. Preview follows its layer-aware rotation value. Capture samples its device-aware rotation value after permissions are resolved, once for each take. A take retains that starting orientation; stop and start a new take to change its portrait/landscape format.

## Camera zoom

Camera preview and recording studio include a zoom slider, +/- controls, supported quick presets, and pinch-to-zoom on the camera image. Zoom applies to the capture device, so it affects both preview and recorded video. Device changes run on the capture queue under a configuration lock, clamp to the active camera's available range, and ramp smoothly. Zoom-out returns to that camera's minimum field of view; it does not switch lenses. Text-only practice hides camera zoom controls. Hardware zoom testing requires an unlocked connected device.

## Phone Village app directory

About TeleHero → More from Phone Village loads the shared public catalog at
`https://phonevillage.net/apps.json`. The Phone Village website uses this same
catalog. Add an entry there and publish Phone Village to make it appear in all
clients using this endpoint; no TeleHero release is needed for catalog changes.
This URL is public metadata, never a place for tokens or private information.

The version 1 schema has `brand.name` (`Phone Village`) and an `apps` array. Each
entry has a stable `id`, `name`, `description`, HTTPS `website`, optional
`appStoreUrl` on apps.apple.com, and a `platforms` dictionary such as
`{"ios":{"status":"soon","url":null}}`. Preserve existing IDs and fields
when adding apps. Mark unreleased apps `soon`; add store URLs only after launch.

The directory refreshes on opening, returning to the app, or pull to refresh.
It keeps the last valid catalog in the system caches directory, then uses
`TeleHero/PhoneVillageApps.json` when no valid cache exists. Network or validation
failures preserve the available list and show a retry message. Unsupported
schema versions, duplicate IDs, unsafe links, and payloads over 1 MB are rejected.
`Checks/PhoneVillageChecks.swift` exercises those validations.

## Script queue and video editing

In Practice or Recording Studio, tap the current script title / Queue. Add scripts
from the local library, reorder them with the arrows, and use Previous/Next to
switch. Wide iPad windows show a right sidebar; compact windows show a sheet.
Switching resets and pauses the prompt. A recording keeps running across script
changes; its title uses the script selected when recording began. The active
script cannot be removed. Queues last for the session and carry from Practice
into Recording Studio when using Record; the saved scripts are never merged.

My takes → select a video → Trim & crop lets you select start/end times and a
centered Original/Square/9:16/16:9 crop. Preview selection uses the same crop
composition as export. Save edited copy creates a new local video with audio;
it preserves the source, handles orientation, and caps cropped output at 1920
pixels on the longest edge. Keep TeleHero open during export.

`Checks/QueueEditingChecks.swift` verifies queue bounds/reordering and creates a
rotated video plus audio fixture, exports all four crop modes, and checks duration,
audio tracks, display aspect, decodable frames, and original-file preservation.
Physical-device camera-to-editor testing is still required before release.

## App Store comparison — October 15, 2026

Compared current App Store listings for Teleprompter (id941620509), Telepromptr
(id572401027), Teleprompter for Video (id1139307843), PromptSmart Pro (id894811756),
BIGVU (id1124958568), and Teleprompter: Captions & Video (id6463623914).
Feature claims are from developer listings, not independent hands-on verification.

TeleHero already has local script management, practice layouts, line cues,
mirroring, recording, script queues, zoom, favorites, export, and trim/crop.
This pass adds the following gaps without accounts or a server dependency:

- PDF and RTF import alongside UTF-8/UTF-16 plain text. Imports extract plain text;
  scanned PDFs need recognized text, locked PDFs need an unlocked copy. Input
  limits: 15 MB, 500 PDF pages, 2 MB extracted text. Files remain on device.
- Hardware-keyboard controls in rehearsal and recording: Space play/pause text,
  R restart, arrows up/down adjust speed by 5 wpm, left/right select queued scripts.
  These shortcuts never start or stop video. Compatible remotes must send those
  keyboard keys; dedicated Bluetooth/Watch/browser remote protocols aren't added.
- Adjustable reading width and an optional guide marker in continuous-scroll
  mode, plus text size/spacing settings directly inside Recording Studio.

Voice-following, automatic subtitles, external-display clean feeds, and custom
remote protocols remain separate features needing dedicated implementation and
validation. No AI, cloud processing, or voice-recognition claim is made.

Sources:
https://apps.apple.com/us/app/teleprompter/id941620509
https://apps.apple.com/us/app/telepromptr/id572401027
https://apps.apple.com/us/app/teleprompter-for-video/id1139307843
https://apps.apple.com/us/app/promptsmart-pro-teleprompter/id894811756
https://apps.apple.com/us/app/bigvu-teleprompter-captions-ai/id1124958568
https://apps.apple.com/us/app/teleprompter-captions-video/id6463623914

## Edit Studio: non-linear sequence projects

Open **Edit studio** in the workspace, or choose **Edit sequence** from a take.
A project contains its own local media copies and an editable clip list.

- Import videos from My takes, and photos/videos from Files or the system Photos picker.
- Photos are inserted as five-second clips; use Image duration or trim controls
  to change their length (up to 30 seconds per source selection). ImageIO applies
  image orientation. A local still-video copy supports the same framing, transitions,
  splitting and export tools as video clips; no media is uploaded.
- In the Source viewer, scrub or mark In/Out; drag the orange handles or use
  frame nudges. Add the selection, choose another section of the same source,
  and add it again. No intermediate video render is needed.
- Select a timeline clip to jump to that part of the sequence. Split at the
  playhead, duplicate/delete, hold and drag to reorder, or use Arrange arrows.
- Apply a new trim to the selected clip, set speed/volume, fit/fill, zoom/pan,
  and cut/dissolve transitions. The viewer supports scrubbing and reframing.
- Add one music/voice-over file with source trim, timeline offset, gain and fades.
- Project canvas, output resolution, and frame rate are editable. Preview and
  export share the same AVFoundation video composition and audio mix. If the live
  player fails, a local 720p preview render provides playback without changing the
  output resolution or project.
- Changes save atomically on commit; a previous valid JSON snapshot supports
  recovery. Undo/redo covers the current editing session. Reopen drafts later
  from Edit Studio. Existing source files are never modified.
- Export renders a temporary project file, then registers a completed video in
  My takes. Failed/cancelled renders are never added as finished takes. Keep the
  app in the foreground; backgrounding cancels rendering and preserves the draft.

Project media copies increase device storage use. Deleting a project removes
its copies, while original takes and exported videos remain. The sequence editor
supports one ordered primary photo/video storyline with its linked audio, not arbitrary
multitrack composites or Final Cut Pro feature parity. See EDITING_RESEARCH.md
for evidence, implemented scope, and remaining pro-editor features.

`Checks/SequenceEditingChecks.swift` generates portrait+audio and silent landscape
fixtures, checks edit/persistence/undo/recovery behavior, renders reordered ranges,
and samples actual video pixels and audio energy to verify cuts, speed, mute,
orientation, dissolves, soundtrack offsets/gain/fades, and cancellation. It also validates canvas, 4K render size, frame rates,
cancellation, invalid edits, and missing-media failure handling.

Run the sequence integration checks on a Mac with Xcode: `zsh Checks/run-sequence-checks.sh`.

Editor audit checks: `zsh Checks/run-editor-audit-checks.sh` tests the actual session,
photo conversion and mixed-media export, plus selection/trim/undo regressions.

See EDITOR_AUDIT.md for concrete repairs, verification evidence and remaining device checks.

For easier assembly, tap a media row to choose a range, or tap its **+** to add the
whole source. **Arrange → Reorder all clips** opens a standard reorder list with
accessible move actions. In Source mode, **Add range** is available on the timeline.

## Front + back cameras

Recording Studio → Single / Both now offers simultaneous front/back capture on
compatible hardware. Rear fills the video and the mirrored selfie feed appears in
a small inset. Swap views before recording to put the selfie feed in the main
frame. Both feeds and microphone audio are saved as one local 720p movie in My
takes. Unsupported devices retain single-camera recording. See
[DUAL_CAMERA_QA.md](../DUAL_CAMERA_QA.md) for checks and remaining device validation.

## Slow reading pace

Reading pace now supports 10–260 WPM across the script editor, rehearsal, and
Recording Studio. Continuous scrolling uses display-frame timestamps and retains
fractional offsets so slow movement is not lost to text-view rounding. Line cues
and countdowns use elapsed clock time. Regression checks in
`Checks/PromptScrollChecks.swift` cover slow movement at 30/60/120 Hz, pause/resume,
speed changes, manual repositioning, completion, and restart.
