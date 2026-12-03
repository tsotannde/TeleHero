# TeleHero editor repair audit

October 15, 2026. This records verified repairs, not a blanket production-readiness claim.

## Repaired

- Files and Photos excluded images. Both now accept photos and videos. Selected
  stills are decoded locally with orientation applied and downsampled to a maximum
  3840-pixel edge. They become editable five-second timeline clips. Image duration
  and trim controls can extend a selection to 30 seconds. Animated images use their
  first frame; overlays and animated-image editing are not implemented.
- Photos import was embedded in an import menu inside a sheet. The picker now opens
  from the editor after the media/tools sheet finishes dismissing.
- Opening another source retained an unrelated timeline selection. Source selection
  now clears that selection; switching a selected clip to its source deliberately
  preserves the editing target.
- In/Out buttons in sequence mode merely opened the source. They now map the
  sequence playhead to source time, switch viewers, and mark the requested boundary.
- A prior player's time callback could overwrite the requested position while a
  preview rebuilt. Rebuilds preserve their target and ignore stale progress updates.
- Drag drops could insert only before a target, so the final position was unreachable.
  Drops now distinguish the target's leading/trailing half. A private, declared clip
  drag type prevents unrelated text drops. Arrange remains available.
- Pan was multiplied by overflow dimensions and did nothing before zoom/crop.
  Pan now moves relative to the canvas/source dimensions even in Fit mode.
- Empty timelines could retain a preparing-preview state. Undoing an import could
  leave a removed source selected. Both states are now reset.
- Viewer gestures were attached above its controls. Gestures now belong to a
  dedicated interaction layer below buttons, avoiding accidental playback on a
  framing-button press.
- Numeric controls now include 44-point increment/decrement buttons, and precision
  no longer rounds 1.25× to 1.2×. Still images have a direct duration control;
  volume is replaced with an explanation when media has no audio.
- Audio-import failures now describe audio rather than incorrectly asking for video.

## Verification

| Area | Evidence |
| --- | --- |
| PNG/JPEG import, rotated EXIF | Actual ImageIO decode and MOV encode; dimensions and exported pixels checked |
| Mixed photo/video render | Actual session export; expected duration and decoded colors checked |
| Photo added to timeline | Native Photos picker on isolated iPhone and iPad simulators; five-second clip and preview confirmed |
| iPhone sheet handoff | Media sheet → Photos → selected photo → sequence viewer confirmed |
| Preview position | Session regression check and native iPhone import jumps to the new clip |
| Duration, zoom, pan, speed | iPad controls change values/timeline; mixed-media export succeeds |
| Source selection and marking | Session tests cover unrelated-source protection, mapped In/Out and applied trims |
| Reorder, undo, persistence | Engine/model tests; image clip remains after simulator app relaunch |
| Export cancellation | Actual session cancellation leaves draft unchanged, no finished take and no partial render files |
| Invalid media | Corrupt-image rejection leaves the project unchanged |
| Existing editing | Repeated ranges, split/duplicate/delete, audio, soundtrack fades, cuts/dissolves, orientation and render-size regression checks pass |
| Builds | Clean iOS Simulator Debug and unsigned iOS device Release builds |

Run `zsh Checks/run-editor-audit-checks.sh` and
`zsh Checks/run-sequence-checks.sh` on a Mac with Xcode. The first uses the actual
session, document, converter and render engine; the second decodes exported video
and audio from generated fixtures.

## Still requiring physical-device validation

Direct long-press drag, touch/pinch/scrub gestures, iCloud-backed imports, HEIC/RAW
coverage, long 4K timelines, low storage and thermals. Simulator live-composition
failures still use the labeled local 720p preview-render fallback. Short synthetic
exports do not establish long-project performance or full Final Cut parity.

## Follow-up usability review

- Added **Arrange → Reorder all clips**, a full list with standard reorder handles
  and accessible Move up/Move down actions. Native iPhone simulator verification
  moved a photo, returned to the timeline and confirmed its new position. Each
  move is one saved edit and can be undone.
- Media rows now have an explicit **+** to append the full video (or a five-second
  photo). Selecting the row still opens range selection. Native insertion was
  verified at the expected timeline position.
- Source mode exposes **Add range** in the timeline toolbar on both compact and
  regular layouts; adding a range switches to the sequence and selects the result. On iPhone, the
  selection sheet closes so the added clip is immediately visible.
- Split is disabled at invalid boundaries and while a preview is rebuilding.
- Preview generation checks prevent superseded builds from replacing newer ones;
  failed-item callbacks also check that they belong to the current player item.
- A source-only image project starts with a five-second range rather than the
  backing source's full duration.
- Take library loading now recovers local MOV files even when JSON decoding fails,
  preserves a copy of the damaged index, filters duplicate/invalid/missing file
  references and clears stale errors after a successful save. Regression checks
  exercise corrupted indexes, backup bytes, duplicate/path filtering and recovery.
- Model checks cover moving multiple clips, undo and invalid reorder indexes.
  Session checks cover full-source insertion and valid/invalid split positions.
