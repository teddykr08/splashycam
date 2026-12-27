# Splashy Cam · v1 audit
December 12, 2026 · Native iPhone app

A skippable setup opens on first launch. Camera use requires no account, payment or upload. The supplied v1 design takes priority over earlier sections where the two conflict. This review covers the native project, leaving the earlier Expo draft untouched.

## Implemented

| Area | Decision and behavior |
| --- | --- |
| Home | Edge-to-edge rear view, small gear, orange shutter, zoom pill with available stops. The camera starts at 1× on the main lens. Physical lens selection is available before recording. Zoom during a take is digital. |
| Recording | Raise to record defaults off in both modes. Tap or use the hardware button on iOS 17.2+. Manual starts require manual stops. Recording and Stats share HUD settings, including the REC and dual-camera indicator. The stop control is live only. |
| Layout | The camera controls rotate with motion. The first orientation of the take determines export rotation. Mods and the palette follow the preview. Review follows the phone into full-screen landscape playback. Video format is selected independently. |
| Mods | Cream side drawer, sky blue switches and outlined edit buttons. Ordinary changes preserve the running session. The camera clock defaults off. The independent export timestamp defaults on. Edited layouts allow per-clip timestamp and target visibility changes. The plain copy omits both. Filters change colors only. No location permission. |
| Front camera | Off by default. Bubble and Split show both views while recording. Previous Hidden preferences resolve to Off. Bubble stays at the top right in live and exported video. Live Split reserves the bottom or right third for the selfie. If dual capture is unavailable, the app tries a single rear lens. Camera frames must arrive before the session is considered ready. |
| Clip design | The post-recording editor supports plus and brackets, palette and custom colors, size, thickness, gap, center dot, outline, opacity, and reset. The editor uses a sample scene with fixed lighting. Review shows the result over the recorded clip. |
| Edit | Discard-edits confirmation, timed trim, adjustable slow-motion range, 1×, 0.5× or 0.25× speed, playback and layout preview. |
| Outputs | 1080×1920 or 1920×1080 at 30 or 60 fps. Slow-motion edits use 30 fps. Rear-only takes open in Stats. Layout offers Stats, No stats, Bubble and Split or Reaction depending on camera configuration. Bubble and Reaction require a front feed. Reaction stacks the views vertically or places them side by side. Fit preserves the entire rear image with a soft background when switching aspect ratios. A separate 1920×1080 rear-only copy is saved for landscape takes at normal speed, using the same trim. This is a rendered copy, not a bit-for-bit source file. |
| Privacy | Camera views share one local video file in separate image regions. The renderer extracts the chosen views. Only explicitly saved outputs go to Photos. Share is user initiated. Previous individual preferences migrate to one local versioned JSON record. Mods → Recent clips retains unedited originals in backup-excluded Application Support for 48 hours unless permanently deleted there. No network service. |

## Differences and open items

- Scope displays a calibrated crosshair before and during recording. Handheld omits calibration and crosshairs. There is no person tracking or lock-on, distance, range cue or haptic target feedback. The clip decoration is applied after recording. Stats uses actual capture data, with no simulated lock or distance.
- Profile, callsign, logos, school colors, and the personalized card are omitted under the v1 instruction. The screen instead shows the actual duration, starting zoom, orientation, filter and speed. The camera uses the mockup's minimal idle and recording treatment without a STANDBY banner.
- The user can zoom manually. Automatic proximity zoom-out is absent. Some devices cannot provide all four shortcuts. Scope mode saves the full rear image at 4K/30 or HD/30 with separate framing metadata. Dual scope capture uses HD/30. In handheld mode, dual capture targets a 1080p rear feed and 720p front feed at 30 fps, falling back to 720p rear when necessary. Single-camera capture prefers a 4K source when it can maintain the selected 60 or 30 fps rate. Handheld capture applies zoom before reducing to 1080p. Rear preview uses up to 1080p. HD capture remains available if UHD is unavailable. A larger export does not recover missing detail. Slow motion uses existing frames without interpolation.
- Freeform HUD repositioning and alternate web/demo-reel production are outside this native v1 update.
- The visual preview uses simulated camera shapes and test colors. It demonstrates the layout, not device image quality. The test tone is added to the synthetic export inputs, not to user recordings.

## Checks

- Simulator checks passed for both orientations of all four layouts plus the plain landscape output. Assertions cover synthetic 1× preview and 2× crop detail, output dimensions, duration, audio timing, selected frame regions, trim, speed, settings migration, filter persistence and raise/lower state transitions.
- The earlier signed device build passed. The latest layout changes were checked in Simulator and with an unsigned device build. Actual camera and microphone quality, both landscape directions, sustained recording, heat, Photos permissions, share dismissal, and playback sync on this build still need hands-on checks. See README.md.


## December 13, 2026 · Clip style preview

- The palette button opens the sample editor before recording. It pauses automatic recording triggers and volume capture while open.
