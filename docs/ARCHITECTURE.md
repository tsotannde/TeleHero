# TeleHero architecture

A source-review guide to the native iPhone/iPad application. Start with the [project overview](../README.md) for setup and current status.

## Workspace and scripts

[`ContentView`](../TeleHero/ContentView.swift) hosts the adaptive workspace and connects the script library, takes, templates, and editing projects. Compact windows use tab navigation; wider windows use a sidebar and adaptive content grids.

[`ScriptStore`](../TeleHero/ScriptStore.swift) owns the local script library. [`ScriptImport`](../TeleHero/ScriptImport.swift) extracts text from supported files. [`ScriptEditor`](../TeleHero/ScriptEditor.swift) handles writing and reading setup. [`ScriptQueue`](../TeleHero/ScriptQueue.swift) maintains session-level script order without merging the saved scripts.

## Prompting and capture

[`RehearsalView`](../TeleHero/RehearsalView.swift) supports continuous scrolling and line cues. [`PromptScrollMotion`](../TeleHero/PromptScrollMotion.swift) retains fractional scroll progress and advances from display timestamps so slow reading does not disappear through rounded positions.

[`RecordingStudio`](../TeleHero/RecordingStudio.swift) coordinates the prompt and recording controls. [`CameraPreview`](../TeleHero/CameraPreview.swift) contains the single-camera session and preview bridge. Camera configuration and lifecycle work use a serial queue. Practice is separate from saving a movie; recording begins when the capture session reports that recording started.

[`DualCamera`](../TeleHero/DualCamera.swift) uses AVCaptureMultiCamSession on compatible hardware. Separate camera samples feed a Core Image compositor and an AVAssetWriter pipeline, with microphone audio written alongside video. [`DualCameraLayout`](../TeleHero/DualCameraLayout.swift) contains the shared layout, rotation, and mirroring geometry. Dual mode checks hardware/format support and records one composed 720p movie. Orientation is fixed for each take; this is not an export of independently editable camera tracks.

## Takes and editing

[`TakeStore`](../TeleHero/TakeStore.swift) manages local movie metadata and recovery of orphaned take files. [`TakesView`](../TeleHero/TakesView.swift) provides review, sharing, and explicit Photos export. [`VideoEdit`](../TeleHero/VideoEdit.swift) handles the simpler trim-and-centered-crop workflow.

The sequence editor separates document state, interaction state, and composition:

| Layer | Responsibility |
| --- | --- |
| [`EditProject`](../TeleHero/EditProject.swift) | Codable media/clip models, project-local media copies, persistence, recovery, and document edits |
| [`SequenceSession`](../TeleHero/SequenceSession.swift) | Selection, source ranges, playhead, import/export coordination, preview state, and cancellation |
| [`SequenceEngine`](../TeleHero/SequenceEngine.swift) | Video composition, transforms, timing, transitions, and audio mixing |
| [`SequenceEditor`](../TeleHero/SequenceEditor.swift) / [`EditTimeline`](../TeleHero/EditTimeline.swift) | Adaptive controls, source/timeline interaction, range selection, and arrangement |
| [`PhotoClipEngine`](../TeleHero/PhotoClipEngine.swift) | Oriented still-image conversion for inclusion in video sequences |

Preview and export share the video-composition/audio-mix pipeline. A local rendered-preview fallback supports playback when the live composition player fails. Export writes a temporary result before registering a completed movie in My takes. Failed or cancelled exports do not become finished takes; projects retain recoverable state.

Edit Studio supports one ordered primary photo/video storyline and a soundtrack. It does not implement arbitrary stacked video tracks or a full professional-editor feature set.

## Storage and network boundary

Scripts, take metadata, movies, and editing projects use local files. Project media copies preserve source independence; they also consume additional device storage. Deleting the app removes its local libraries, so exports remain the user's backup boundary.

[`PhoneVillageCatalog`](../TeleHero/PhoneVillageCatalog.swift) is the optional network-facing directory client. It validates the public catalog, limits payload size, checks links, caches valid results, and falls back to bundled data. It is not a script-sync or media-upload service.

The public website and its prompting demo are separate from the native app. Serving that website does not run a capture session, an export worker, or a backend for editing projects.

## Verification boundaries

The [`Checks`](../Checks/) folder includes model checks and generated-media integration checks. The media checks inspect actual export properties and decoded content rather than only asserting that a file exists.

Hardware capture, microphone synchronization, interruptions, rotation continuity, thermal behavior, Photos export, and accessibility still require physical-device acceptance checks. See [dual-camera QA](../DUAL_CAMERA_QA.md), the [editor audit](../EDITOR_AUDIT.md), and [engineering notes](ENGINEERING_NOTES.md).

Creator captions, silence cleanup, voice-guided scrolling, and StoreKit purchasing are roadmap items. No current processing path in this guide depends on those planned features.
