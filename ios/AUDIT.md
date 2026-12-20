# Splashy Cam · v1 audit
December 12, 2026 · Native iPhone app

The camera opens directly, without onboarding, accounts, payments or uploads. The supplied v1 design takes priority over earlier sections where the two conflict. This review covers the native project, leaving the earlier Expo draft untouched.

## Implemented

| Area | Decision and behavior |
| --- | --- |
| Home | Edge-to-edge rear view, small gear, orange shutter, zoom pill with available stops. Ultra-wide preferred. A compatible dual-camera pair takes priority over a single ultra-wide lens. Zoom is digital on the selected rear lens. |
| Recording | Raise to record defaults on after a stable lowering motion. Tap or use the hardware button on iOS 17.2+. Manual starts require manual stops. Recording shows the red dot, optional timer, dual-camera indicator and stop control. |
| Layout | The camera controls rotate with motion. The first orientation of the take determines export rotation. Mods and the palette follow the preview. Clip review stays portrait. |
| Mods | Cream side drawer, sky blue switches and outlined edit buttons. Ordinary changes preserve the running session. Clock defaults off. Filters change colors only. No location permission. |
| Front camera | Off by default. Bubble and Split show both views while recording. Previous Hidden preferences resolve to Off. Bubble stays at the top right in live and exported video. Split uses equal stacked panes in portrait and side-by-side panes in landscape. If dual capture is unavailable, the app tries a single rear lens. Camera frames must arrive before the session is considered ready. |
| Clip design | The post-recording editor supports plus and brackets, palette and custom colors, size, thickness, gap, center dot, outline, opacity, and reset. The editor uses a sample scene with fixed lighting. Review shows the result over the recorded clip. |
| Edit | Delete confirmation, timed trim, adjustable slow-motion range, 1×, 0.5× or 0.25× speed, playback and layout preview. |
| Outputs | 1080×1920 at 30 fps. Every take opens in Clean. Save As lists Stats, Clean, Bubble and Reaction. Bubble and Reaction require a front feed. Split layouts have a 1080×1010 upper region. Clean leaves text space for landscape footage. A separate 1920×1080 rear-only copy is saved for landscape takes at normal speed, using the same trim. This is a rendered copy, not a bit-for-bit source file. |
| Privacy | Camera views share one temporary video file in separate image regions. The renderer extracts the chosen views. Only explicitly saved outputs go to Photos. Share is user initiated. Previous individual preferences migrate to one local versioned JSON record. No clip library or network service. |

## Differences and open items

- The camera displays the selected crosshair before and during recording. There is no mounted calibration, person tracking or lock-on, distance, range cue or haptic target feedback. The clip decoration is applied after recording. Stats uses actual capture data, with no simulated lock or distance.
- Profile, callsign, logos, school colors, and the personalized card are omitted under the v1 instruction. The screen instead shows the actual duration, starting zoom, orientation, filter and speed. The camera uses the mockup's minimal idle and recording treatment without a STANDBY banner.
- The user can zoom manually. Automatic proximity zoom-out is absent. Some devices cannot provide all four shortcuts. Dual capture targets up to 720p per view at 30 fps. Single-camera capture attempts 1080p60 when supported. A larger export does not recover missing detail. Slow motion uses existing frames without interpolation.
- Freeform HUD repositioning and alternate web/demo-reel production are outside this native v1 update. No TestFlight submission or GitHub push was made.
- The visual preview uses simulated camera shapes and test colors. It demonstrates the layout, not device image quality. The test tone is added to the synthetic export inputs, not to user recordings.

## Checks

- Simulator checks passed for all four vertical layouts plus the plain landscape output. Assertions cover output dimensions, duration, audio timing, selected frame regions, trim, speed, settings migration, filter persistence and raise/lower state transitions.
- The earlier signed device build passed. The latest layout changes were checked in Simulator and with an unsigned device build. Actual camera and microphone quality, both landscape directions, sustained recording, heat, Photos permissions, share dismissal, and playback sync on this build still need hands-on checks. See README.md.


## December 13, 2026 · Clip style preview

- The palette button opens the sample editor before recording. It pauses automatic recording triggers and volume capture while open.
