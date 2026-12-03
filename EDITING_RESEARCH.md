# TeleHero Edit Studio: research and workflow

Research date: October 15, 2026. This is a qualitative sample of public listings,
visible customer reviews, and documented workflows, not a representative survey
or a claim of hands-on testing of competing apps.

## Evidence and implications

- VN advertises a multi-track timeline, precise trim/merge, speed changes,
  non-destructive drafts, and undo/redo. One visible review (December 2, 2022)
  praises flexibility but describes missing work after reopening; a different
  visible review (October 31, 2024) asks for richer audio and transition tools.
  Implication: durable drafts and repeatable exports matter at least as much as
  the number of effects. https://apps.apple.com/us/app/vn-photo-video-editor/id1343581380
- LumaFusion's current listing emphasizes timeline keyboard actions and export
  improvements. Its established source-selection workflow makes choosing ranges
  before assembling a story a useful model for TeleHero.
  https://apps.apple.com/us/app/lumafusion/id1062022008
- Apple's Final Cut Pro for iPad guide treats splitting at the playhead and
  rearranging timeline clips as direct, central operations. TeleHero should have
  visible versions of these actions, not bury them behind single-file exports.
  https://support.apple.com/en-nz/guide/final-cut-pro-ipad/dev5ba3d4f0b/ipados
  https://support.apple.com/en-euro/guide/final-cut-pro-ipad/devf876a61a6/ipados

- InShot reviews praise quick, accurate editing on iPad (September 29, 2022),
  while a September 6, 2025 review reports drafts losing access after originals
  were deleted from Photos. This directly supports project-owned media copies.
  https://apps.apple.com/us/app/inshot-video-editor/id997362197?see-all=reviews
- Another visible InShot review reports slow or failed exports for long videos
  with many effects. This supports progress/cancel controls and makes long-project
  performance a release gate, not something a short fixture test establishes.
  The page presents this review with a relative date, so its exact date is not
  independently established here.
  https://apps.apple.com/us/app/inshot-video-editor/id997362197?platform=iphone&see-all=reviews
- iMovie documents simple shot-list reordering, adding music/narration, and later
  advancing into more complex effects and titles. Its visible reviews also value
  simple combining and raise audio-selection friction. Implication: keep selection,
  assembly and audio import explicit and accessible on a small display.
  https://apps.apple.com/us/app/imovie/id377298193?platform=ipad
  https://apps.apple.com/us/app/imovie/id377298193?platform=ipad&see-all=reviews

## Implemented workflow

1. Import a take, or select photos/videos from Files or Photos into a project. Projects
   own media copies so deleting an original take does not invalidate a draft.
2. Open a source, scrub, mark In/Out or drag range handles, and append that range.
   Repeat with other portions of the same source without duplicating its file.
3. Select clips on the timeline. Split at the playhead; duplicate/remove clips;
   drag to reorder or use earlier/later actions. Sequence edits close gaps.
4. Adjust clip speed, audio level, framing, zoom/pan, and cut/dissolve transitions.
   Add one local music/voice-over file, trim it, position its start, and set gain
   and fades. Choose canvas, 720p/1080p/4K resolution, and 24/25/30/60 fps output.
5. Preview the composed sequence. Export uses the same composition and audio mix.
   A failed live player falls back to a local 720p rendered preview.
   Save as a new take; source files and the editable project stay unchanged.
6. Every committed change is atomically saved. A previous project snapshot is
   kept for recovery; undo/redo is available during the open editing session.

## Boundaries and release checks

This is a non-linear sequence editor, not a claim of Final Cut Pro feature parity.
Multicam, arbitrary overlay tracks, titles/keyframes, multiple independent audio lanes,
color grading/LUTs, HDR mastering, caption authoring, reverse playback, and
background rendering need separate implementations. Render is on-device, SDR,
and foreground; cancel/background interruption preserves the draft. Output
resolution can upscale low-resolution sources; it cannot create missing detail.

Before store release, test long 4K projects, imports from iCloud/Photos, low disk
space, large mixed-codec timelines, app interruption during import/render,
Bluetooth/keyboard accessibility, and real iPhone/iPad thermals and export time.

## Verification performed

- Clean Debug build for iOS Simulator and unsigned Release build for iOS devices.
- On isolated iOS/iPadOS 26.4.1 simulators: source and sequence playback, frame
  adjustment, repeated-source append, split, earlier/later arrangement, undo,
  save/relaunch persistence, and successful export. iPhone portrait/landscape
  layouts and the tools sheet were inspected. Direct long-press drag still needs
  a touch-device check; Arrange provides explicit ordering controls.
- The simulator's live AVFoundation composition player returned -19230 while
  its exporter succeeded. A failure notification now activates a local 720p
  preview render, labeled in the viewer. Native live playback on physical devices
  remains a required check. Preview-render fallback can take time on long drafts.
- The actual model/render engine is exercised by
  `zsh Checks/run-sequence-checks.sh`: real synthetic MOV/WAV fixtures, decoded
  frame colors, mixed orientations, speed/mute, soundtrack gain/offset/fades,
  cut/dissolve duration, persistence recovery, undo/redo and failure cases.
- Existing script/take persistence, text import, script queue and quick crop
  regression checks passed. No physical-device performance or App Store readiness
  claim follows from these simulator and macOS tests.

The follow-up repair pass adds still-image clips and corrects source selection,
marking, preview-position, drag insertion and framing defects. See EDITOR_AUDIT.md
for the actual verification record.
