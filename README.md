<p>
  <img src="TeleHero/Assets.xcassets/BrandMark.imageset/BrandMark.png" width="88" height="88" alt="TeleHero app icon">
</p>

# TeleHero

An iPhone and iPad teleprompter, camera recorder, and local video-editing workspace.

**Active development · iOS/iPadOS 17+.** Edit Studio is beta. The [product website](https://telehero.phonevillage.net/) is published; a public App Store release has not been verified.

## The project

TeleHero explores the whole workflow behind a scripted video: getting words onto the page, finding a comfortable reading pace, recording a take, and assembling the parts worth keeping. The native app uses SwiftUI and UIKit for its adaptive workspace, AVFoundation for capture and editing, and Core Image for dual-camera composition.

Scripts, recordings, and editing projects stay on the device. The public website offers product information and a separate browser-based prompting demo. An optional Phone Village directory fetches public app metadata; it is separate from the creative workflow.

Powered by [Phone Village](https://phonevillage.net/).

## Start exploring

| Interested in… | Start here | What to look for |
| --- | --- | --- |
| iOS interface development | [Workspace](TeleHero/ContentView.swift) · [Script editor](TeleHero/ScriptEditor.swift) | Compact navigation, tablet sidebars, adaptive grids, and reading setup |
| Persistent state | [Script store](TeleHero/ScriptStore.swift) · [Edit project](TeleHero/EditProject.swift) | Local JSON storage, atomic writes, recovery snapshots, and session undo/redo |
| Teleprompter behavior | [Rehearsal](TeleHero/RehearsalView.swift) · [Scroll motion](TeleHero/PromptScrollMotion.swift) · [Script queue](TeleHero/ScriptQueue.swift) | Continuous scrolling, fractional progress at slow speeds, line cues, and script switching |
| Camera integration | [Recording studio](TeleHero/RecordingStudio.swift) · [Camera session](TeleHero/CameraPreview.swift) | Capture lifecycle, permissions, preview attachment, zoom, interruptions, and orientation |
| Media processing | [Dual camera](TeleHero/DualCamera.swift) · [Compositor geometry](TeleHero/DualCameraLayout.swift) | Compatible-device front/back capture, picture-in-picture, mirroring, and movie encoding |
| Video editing | [Editor UI](TeleHero/SequenceEditor.swift) · [Session](TeleHero/SequenceSession.swift) · [Composition engine](TeleHero/SequenceEngine.swift) | Source ranges, timeline operations, preview/export composition, and soundtrack mixing |
| Regression testing | [Checks](Checks/) · [Editor audit](EDITOR_AUDIT.md) | Generated photo/video fixtures, persistence, decoded-frame assertions, and failure recovery |
| Lightweight networking | [Phone Village catalog](TeleHero/PhoneVillageCatalog.swift) | Catalog validation, cached/bundled fallback, and safe outbound links |

For the workflow and implementation boundaries, see the [architecture guide](docs/ARCHITECTURE.md).

## How a take becomes a finished video

```mermaid
flowchart LR
    A[Write or import a script] --> B[Script library and queue]
    B --> C[Practice]
    B --> D[Recording Studio]
    C --> D
    D --> E[Local take library]
    F[Photos or Files] --> G[Edit Studio]
    E --> G
    G --> H[Local edited take]
    E --> I[Share or save to Photos]
    H --> I
```

Practice scrolls the script without saving a recording. Recording Studio captures camera and microphone media; prompt text is not burned into the movie. Edit Studio builds a local sequence from selected photo/video ranges and exports a new take, preserving the source files.

The website demo does not use the camera or microphone. It does not run the native capture or editing pipeline.

## What's implemented

- **Script preparation:** local library, search, favorites, categories, templates, plain-text/PDF/RTF import, line-break editing, and target-duration pace calculation.
- **Prompting:** continuous scrolling or line cues, 10–260 WPM, text size/spacing, reading width, mirroring, countdown, looping, keyboard controls, and a reorderable script queue.
- **Camera recording:** separate practice/recording modes, microphone audio, zoom and framing guides, orientation handling, local take storage, playback, sharing, and Photos export.
- **Dual-camera composition:** compatible-device front/back capture, a mirrored selfie inset, pre-recording view swapping, and a local 720p H.264/AAC movie.
- **Edit Studio:** photo/video import, multiple selections from a source, clip splitting and reordering, trim/crop, speed/volume, fit/fill and zoom/pan, transitions, a soundtrack, saved drafts, and session undo/redo.
- **Resilience:** atomic saves, project recovery snapshots, take-file recovery, and cleanup of failed or cancelled exports.

## What remains unfinished

| Area | Current boundary |
| --- | --- |
| Edit Studio | Beta; one ordered primary storyline with linked audio, rather than an arbitrary multitrack compositor |
| Creator upgrade | Captions, silence cleanup, and voice-guided scrolling are planned; StoreKit purchasing/restoration is not implemented |
| Camera acceptance | Broader physical-device checks remain for live dual capture, audio sync, rotation continuity, interruptions, low storage, and thermal load |
| Mobile distribution | Release-archive work is recorded; no verified public App Store release is claimed here |
| iPhone Duo | Device-specific layouts and folding transitions have not been verified |

Generated-media checks and simulator runs do not establish live hardware behavior. The remaining device checks are recorded in [dual-camera QA](DUAL_CAMERA_QA.md) and the [editor audit](EDITOR_AUDIT.md).

## Repository layout

```text
TeleHero/
├── TeleHero/                   SwiftUI app, capture, editing, storage, and assets
├── TeleHero.xcodeproj/          Native Xcode project
├── TeleHero-Info.plist          App configuration
├── Checks/                     Swift regression checks and media-check runners
├── docs/
│   ├── ARCHITECTURE.md          Workflow, ownership, and implementation boundaries
│   └── ENGINEERING_NOTES.md     Detailed development and verification notes
├── DUAL_CAMERA_QA.md            Camera implementation and remaining hardware checks
├── EDITOR_AUDIT.md              Editor repairs and verification evidence
├── EDITING_RESEARCH.md          Research and editing scope
└── CONTRIBUTING.md             Issue reports, changes, and verification guidance
```

The published website is a separate surface; its source is not included in this repository.

## Try the source locally

### Native app

```sh
git clone https://github.com/tsotannde/TeleHero.git
cd TeleHero
open TeleHero.xcodeproj
```

Select the **TeleHero** scheme and an iPhone or iPad destination in Xcode. For physical hardware, configure your own development team and a bundle identifier your team can provision. The checked-in signing configuration belongs to the original development setup.

A simulator can exercise scripting and layouts. Use compatible physical hardware for camera, microphone, dual-camera, and Photos-export validation. Core creative workflows require no backend service or API key.

For an unsigned compilation check with full Xcode installed:

```sh
xcodebuild -project TeleHero.xcodeproj \
  -scheme TeleHero \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

### Media regression checks

Run from the repository root on a Mac with Xcode. These runners target macOS 15 or newer:

```sh
zsh Checks/run-sequence-checks.sh
zsh Checks/run-editor-audit-checks.sh
bash Checks/run-dual-camera-checks.sh
```

The checks generate media fixtures to exercise composition, editing, persistence, photo orientation, mirroring, rotation, cancellation, and export. Additional Swift checks cover scripts, import, queues, catalog validation, and slow scrolling. See [engineering notes](docs/ENGINEERING_NOTES.md) for details; these checks are not a substitute for device acceptance testing.

### Website demo

Visit [telehero.phonevillage.net](https://telehero.phonevillage.net/) to try the browser-based reading demo. It scrolls sample text without accessing the camera or recording media.

## Project record

The public repository begins with a source snapshot rather than the earlier development history. Build output, personal Xcode state, signing material, and device recordings are excluded through the repository's ignore rules.

Scripts, takes, and editing projects are stored locally. The optional Phone Village directory fetches a public catalog with validation and cached/bundled fallback; it does not upload scripts or recordings. Export copies of work you want to keep before deleting the app.

For implementation history, see [engineering notes](docs/ENGINEERING_NOTES.md). To report a problem or propose a change, read the [contribution guide](CONTRIBUTING.md) and open an [issue](https://github.com/tsotannde/TeleHero/issues).
