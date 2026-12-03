<p align="center">
  <img src="TeleHero/Assets.xcassets/BrandMark.imageset/BrandMark.png" width="96" height="96" alt="TeleHero logo">
</p>

# TeleHero

**Your words. Your moment.**

A native iPhone and iPad teleprompter for turning a script into a confident take. Write or import your words, rehearse at your own pace, record with your camera, and assemble the parts you want to keep—all with local media processing.

**[Explore the website & web demo](https://telehero.phonevillage.net/)** · **[Getting started](#run-it-locally)** · **[Engineering notes](docs/ENGINEERING_NOTES.md)** · **[Contributing](CONTRIBUTING.md)**

Powered by [Phone Village](https://phonevillage.net/).

## Project status

**Active development · iPhone & iPad · iOS/iPadOS 17+**

This is the native application source. The published website includes a separate browser-based prompting demo; it does not establish that the mobile app is available on the App Store.

- The scripting, prompting, recording, queue, and editing workflows are implemented in the source.
- **Edit Studio is beta.** Camera and editing workflows still need broader physical-device acceptance testing.
- Simultaneous front/back recording requires compatible hardware. Simulator checks do not validate live camera capture.
- Creator features—captions, silence cleanup, and voice-guided scrolling—and in-app purchasing are **planned, not implemented**.
- This repository does not claim a verified public App Store release. See the website for availability updates.

## What you can build with it

| Workflow | Included tools |
| --- | --- |
| **Prepare a script** | Write and paste text; import plain text, PDF, or RTF; preserve line breaks; use starter templates; organize with search, favorites, and categories. |
| **Find your pace** | Continuous scrolling or line cues, 10–260 WPM, adjustable type and spacing, reading width, guide marker, mirroring, countdown, and looping. |
| **Keep the flow** | Queue multiple scripts, reorder them, and move between scripts. Wider iPad windows offer a queue sidebar. |
| **Rehearse or record** | Separate practice and recording modes, camera overlay/split layouts, single-camera zoom, framing guides, and microphone audio. Prompt text stays out of the saved movie. |
| **Use both cameras** | Compatible-device front/back capture, picture-in-picture composition, and pre-recording view swapping in a local 720p movie. |
| **Review and edit** | Local take library, keeper stars, trim/crop, photo/video sequences, selected source ranges, split/reorder, speed and volume, transitions, and a soundtrack. |
| **Keep your work** | Saved editing drafts, session undo/redo, recovery snapshots, native sharing, and explicit Photos export. |

Edit Studio uses one ordered primary photo/video storyline with linked audio. It is not a full multitrack editor or a claim of Final Cut Pro feature parity.

## Run it locally

### Requirements

- A Mac with Xcode and an installed iOS SDK capable of building this project.
- An iPhone/iPad simulator for scripting and layout exploration.
- A compatible physical device for camera, microphone, dual-camera, and Photos-export testing.
- Your own Apple development signing configuration when running on a physical device.

### Open the app

```sh
git clone https://github.com/tsotannde/TeleHero.git
cd TeleHero
open TeleHero.xcodeproj
```

1. Select the **TeleHero** scheme and an iPhone or iPad destination.
2. For a physical device, open **Signing & Capabilities**, select your development team, and use a bundle identifier your team can provision. The checked-in signing settings belong to the original development setup.
3. Build and run. Grant camera and microphone access when trying recording; Photos access is requested when saving a take there.

No backend service or API key is needed for the core creative workflows. The Simulator cannot provide live camera capture; use a physical device to test recording.

### Build without device signing

```sh
xcodebuild -project TeleHero.xcodeproj \
  -scheme TeleHero \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

This checks compilation. It does not produce an App Store upload or verify camera behavior.

## How the project is organized

| Area | Main source files |
| --- | --- |
| App and adaptive workspace | `MyApp.swift`, `ContentView.swift`, `DesignSystem.swift` |
| Scripts, import, and queues | `ScriptStore.swift`, `ScriptEditor.swift`, `ScriptImport.swift`, `ScriptQueue.swift` |
| Prompting and rehearsal | `RehearsalView.swift`, `PromptScrollMotion.swift`, `PromptReadingTools.swift` |
| Camera and recording | `RecordingStudio.swift`, `CameraPreview.swift`, `DualCamera.swift`, `DualCameraLayout.swift` |
| Takes and simple editing | `TakeStore.swift`, `TakesView.swift`, `VideoEdit.swift` |
| Sequence editing | `EditProject.swift`, `SequenceSession.swift`, `SequenceEngine.swift`, `SequenceEditor.swift`, `EditTimeline.swift`, `PhotoClipEngine.swift` |
| Shared app directory | `PhoneVillageCatalog.swift`, `PhoneVillage.swift` |
| Regression checks | [`Checks/`](Checks/) |

Application source is in [`TeleHero/`](TeleHero/). The UI uses SwiftUI with UIKit integration; capture, playback, composition, and export use Apple's native media frameworks.

## Local storage and networking

Scripts, recorded takes, and editing projects are stored on the device. Core creative workflows do not upload them to Phone Village servers. Editing projects retain their own media copies so the source files can remain unchanged.

The optional **More from Phone Village** directory fetches a public catalog from `https://phonevillage.net/apps.json`, validates it, and falls back to cached or bundled data. It does not upload scripts or recordings. Sharing and Photos export happen when the user chooses them.

Deleting the app removes its local libraries. Export copies of anything you want to keep.

## Checks and verification

The repository includes executable Swift checks, including generated-media integration checks. Run these from the repository root on a Mac with full Xcode installed; the media check scripts target macOS 15 or newer.

```sh
# Local sequence composition, persistence, and export checks
zsh Checks/run-sequence-checks.sh

# Photo import, editing-session, and mixed-media export checks
zsh Checks/run-editor-audit-checks.sh

# Dual-camera composition, mirroring, rotation, and encoded-frame checks
bash Checks/run-dual-camera-checks.sh
```

Additional checks cover script storage/import, queue behavior, the public app catalog, and slow scrolling. See [engineering notes](docs/ENGINEERING_NOTES.md) for more detail.

Automated media fixtures and simulator runs are useful regression evidence, but do not replace device tests for capture, audio sync, interruptions, sensor orientation, thermal load, or Photos export. Remaining checks are documented in [dual-camera QA](DUAL_CAMERA_QA.md) and the [editor audit](EDITOR_AUDIT.md).

## Learn more or contribute

- [Product website and interactive demo](https://telehero.phonevillage.net/)
- [Engineering notes](docs/ENGINEERING_NOTES.md)
- [Editing research and scope](EDITING_RESEARCH.md)
- [Editor audit](EDITOR_AUDIT.md)
- [Dual-camera QA](DUAL_CAMERA_QA.md)
- [Contribution guide](CONTRIBUTING.md)
- [Report an issue](https://github.com/tsotannde/TeleHero/issues)

Found a problem? Include your device, OS version, steps to reproduce, and whether it happened during practice, recording, or editing. Use sample media rather than private recordings.
