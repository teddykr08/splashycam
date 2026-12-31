# Splashy Cam for iPhone

Open **SplashyCam.xcodeproj** in Xcode 16 or newer. This SwiftUI app targets iOS 17 and later, with no packages, service accounts or backend. The native app is independent of the older Expo app. The bundle identifier starts at `txt.teddy.splashycam` to match that draft.

## Release checks

Keep the release branch on `native-ios`. Increase both CURRENT_PROJECT_VERSION values with each build. Commit the change, push it, and run `ios/Tests/release.sh` from the repository root before every TestFlight or App Store upload. Stop on any failure. Archive only the tested commit. Before submitting an existing archive, run the checks again and verify its version, build and commit match.

When adding or removing source files, resources or tests, update `Tests/ReleaseInputs.xcfilelist` so the sandboxed archive step can check every file.

The script requires Xcode with an iOS simulator runtime and uses a disposable simulator. It checks both modes across process restarts, compares Scope and Handheld recording screens in portrait and landscape, compares frames from exported movies, and terminates a running writer before reopening twice to verify recovery and Photos delivery. The Xcode archive phase requires a matching local test receipt. Organizer uploads of preexisting archives do not run Xcode build phases.

### Physical iPhone sign-off

Use a consenting tester. Check the version, build and mode at the bottom of Mods. Enable End on me and select a distinctive look in Advanced. Keep the optional clean copy off for the single-copy test. Allow Photos additions. Record at least ten seconds with sound and change zoom midway. Repeat separately for each interruption.

1. Call the recording iPhone from another phone and answer.
2. Lock the recording iPhone, wait, then unlock.
3. Open the app switcher during capture, swipe the app away, then relaunch.

For each run, check the saved message, open the clip, verify audio, duration, zoom, HUD, look and absence of a selfie ending. Confirm one original in Recent clips and one matching Photos video. Relaunch twice to check for duplicates. Repeat with Photos access initially denied, then grant it and reopen. Verify settings and mode after a device restart and an in-place update. A forced termination can lose unflushed samples. With add-only Photos access, an interrupted import with no completion callback must be checked in Photos before creating a new copy.

### Camera regression checks

On a fresh install, Raise to Record, both cameras and End on me start off. AUTO indicates that lowering and lifting can start video and sound. + SELFIE indicates that stopping manually can start the front-camera ending. A host code can request both cameras in both modes and a separate selfie ending. It cannot enable Raise to Record.

Run `-checkMovie -checkBox` to decode the box edges, black bands and crosshair for both capture orientations, framing choices, formats and camera modes. Add `-samples` for three-second test clips in the simulator app’s tmp folder. Run the simulator with `-checkMovie`, `-checkMovie -checkEnding`, `-checkMovie -checkCrosshair` and `-checkMovie -checkScope` separately. Check tmp/check.txt for PASS after each run. For the physical device check, use a consenting tester and a supported iPhone. Verify both camera modes with the following steps.

1. Preview code 243H and skip. Verify the camera preferences stay off. Accept the code in Host rules and check the circled 2 and + SELFIE. Confirm AUTO remains off.
2. Enable Raise to Record. Check AUTO, lower then lift to start, and lower to stop. Play the clip and confirm audio, both views and no selfie ending.
3. Stop manually and check the front preview, REC SELFIE countdown and Stop button. Verify the ending plays with sound.
4. Override both cameras, reset to host settings, then remove the rules. Verify the prior choices in Scope and Handheld after relaunch.
5. Start with both modes rear-only. Accept 243H, select Handheld → Split in Advanced, then switch to Scope. Remove the code and relaunch. Check both modes for rear-only video and no selfie. Repeat by replacing 243H with 223B (date only). Repeat with just one mode enabled before acceptance. Only that mode should retain the front camera.
6. With 243H active, switch off Record yourself and End on me separately. Relaunch before removing the code. Record, stop and replay in both modes. Neither setting should turn itself back on. Test Skip during preparation, then lock the phone during a separate countdown and verify the original remains playable.
7. Deny camera and microphone permission separately and test recovery in Settings. Test a device without simultaneous capture support, low storage, interruption, both landscape rotations and portrait. Check preview recovery, audio sync, saved orientation and playback from Photos.

### App Review and listing

Splashy Cam records recreational water games. Choose Skip on the host screen, then Holding my phone. No account, purchase or mount is required. Scope also works without attaching anything. The shop link is for an optional physical mount and strap. It does not unlock app features.

Use consenting players, colorful water toys and a permitted play area. Show the game context before close-ups of Scope. Exclude realistic firearms, bystanders, driving, trespassing, threats and unsafe pursuit. Check the final screenshots and previews against the submitted build.

## Scope view

Choose **Scope** or **Handheld** in **Mods → Camera**. First launch offers host code entry and Skip before requesting camera and microphone access on the filming setup screen. Mounted opens a guide and live aim check. Handheld goes straight to the camera. Skipping keeps the current mode, which defaults to Scope. Handheld fills the screen. A host can request a crosshair in the viewfinder and saved clip. Date and target settings still apply. Raise to record is off by default and shares one switch across both modes.

In Scope, hold the phone sideways for a top mount or upright for a side mount. The camera loads the saved zero for that rotation and lens. Open **Mods → Aim** for calibration. **Left-handed** moves the landscape controls to the left. The camera fills the screen behind the transparent HUD. The corner marks frame the live picture. In landscape, zoom sits above the centered shutter with Mods below. In portrait the shutter sits above the HUD footer. Choose **Adjust aim**, spray at a target about 5 m away and tap the impact. Spray again to check, then use the arrows to fine-tune. Use the undo arrow to reverse a tap or nudge. **Skip for now** discards the draft. **Looks good** saves it. **Mods → Aim → Undo last aim change** restores the previous saved aim, including after a reset. Changes save on the phone for this orientation and physical lens. The 2× shortcut shares the main lens zero. Reset restores the 2-inch correction at 5 m for the active profile. Landscape also aims the view 2 inches lower at that distance to account for the mount height.

Scope records the full rear picture at 30 fps, preferring 4K for rear-only capture and using HD for dual capture or when 4K is unavailable. Clips default to vertical unless a host chose landscape. **Scope** uses the widest cut centered on the recorded aim at the recorded zoom. The 1080 × 1200 picture sits between two 360-pixel black bands on a 1080 × 1920 canvas. Landscape uses a 1200 × 1080 picture between black side bands. Split places the front feed along the bottom or right edge without moving the rear aim. **Full** fits the entire original rear feed with black padding and projects the calibrated crosshair onto it. Sideways Handheld starts with the centered box without a crosshair. Upright Handheld fills vertical clips with the HUD over the video. The optional clean copy always keeps the entire rear picture. See [the field test](Tests/Sight.md).

## End on me

Enable **Mods → Clip options → End on me** to record a separate front-camera reaction with sound. The switch defaults off and is remembered independently of Bubble and Split. A manual stop saves the main clip in Recent clips before starting the countdown. Tap Skip while preparing to omit it or Stop during the countdown to keep a shorter reaction. Automatic lowering, backgrounding and capture interruptions skip the ending.

Review includes the reaction after a short splash. Trim and speed edits affect the main recording only. Turn off **End on me** in Edit → Clip options to leave out both the splash and reaction. If the ending fails, retry or explicitly choose to continue without it. The optional clean copy stays rear-only. A completed reaction expires or is deleted with its original.

For device testing, check portrait and both landscape directions in Scope and Handheld. Test the full countdown, early stop, camera interruption and backgrounding during the handoff. Reopen from Recent clips and check sound, face orientation, splash, date and branding with the ending included and removed.

## Run on an iPhone

1. Use **Xcode → Settings → Apple Accounts** to add your own Apple Account. A personal team works for initial device testing. For the shared app, use an account invited to the developer team that manages the bundle ID.
2. Connect and unlock the iPhone. Trust the Mac if asked. Enable Developer Mode under **Settings → Privacy & Security** on the iPhone if prompted, restart and confirm.
3. In Xcode select the blue SplashyCam project, then **Targets → SplashyCam → Signing & Capabilities**. Enable **Automatically manage signing** and pick the team. If the team cannot register the existing ID, use a unique identifier for local testing. Restore the distribution team's ID before archiving.
4. Pick the iPhone in the toolbar, press **⌘R** and grant camera and microphone access. Allow motion access if prompted. Photos add-only access is requested when saving.
5. The small “2” next to REC means both cameras are active. Get permission from everyone you record. The front camera defaults to Off. Bubble and Split show and record both cameras on supported phones.

## Privacy and support

Open Mods → Recent clips within 48 hours to play, re-edit or save the original to Photos. Choosing **start over** returns to the camera immediately and keeps the original on this iPhone until it expires. Delete now in Recent clips permanently removes the original without affecting saved copies. Originals are excluded from iCloud Backup. Expired clips are removed while the app is running or when it next opens.

If you leave while recording, Splashy Cam tries to finish the file. After a crash, reopen the app and check Recent clips. The end may be missing, and very short recordings may not be recoverable. A low storage warning means you should free up space. Recording may stop early.

Scroll to the bottom of **Mods** for **Privacy Policy** and **Contact Support**. The policy opens offline. Support opens a draft addressed to splashycam.shop@gmail.com or offers to copy the address when no mail app is available. Both controls are available through the gear even if camera access is denied.

[Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)

## Find your settings in Mods

Choose **Basic** or **Advanced** at the top of Mods. Basic is the default on a fresh install. The app remembers this choice independently from camera settings. Both modes show the live HUD. Basic has a single **Record yourself** switch, off by default. Advanced adds recording controls, Aim in Scope, Display, filters, layout defaults and slow motion.

Both modes have the same **Clip options**. Date and time and Target name affect exported labels. End on me controls the optional recording after a manual stop. Also save a clean copy starts off. Turn it on for a second rear-only video in the original orientation with the same trim, at normal speed, without overlays, filters, front video or an ending. Share sends only the selected video.

Open **Mods → Host rules → make a code for my game** in either mode. Choose the requested clip features, then copy or share the code. Creating a code has no effect on the host’s own recording settings. Codes work offline without accounts. Players can enter one at first launch or in Host rules. Only **use these rules** applies it. A circled 2 beside REC indicates dual recording. Recording both views requires compatible hardware.

Requested options stay editable. **changed** indicates a difference from the saved request. Reset restores only the requested settings. Crosshair style, zero, zoom, trim, slow motion, mode and target text stay with the player. If a target is requested and missing, Save offers a name field and an option to continue without one. A name entered at Save only labels the current edit. Only Mods sets the default for future takes. Remove host rules releases the request and restores previously off options that were enabled by that request.

Each menu starts at **Player’s choice**. A host can request a format, layout, framing and filter, and can set any of the six switches on or off. Requesting a front layout alone does not start the front camera. Bubble and Split fall back to Clean without front footage. Extended codes use six characters starting with 3, including a check digit. Run `-checkMovie -checkHostSave` on a disposable simulator with Photos add access to test a generated code and automatic save.

Version 2 emits four characters for requests that only turn switches on. The leading 2 is the version. The next two characters encode a six-bit mask in base 31, most significant digit first. From low to high the bits represent timestamp, target required, ending, clean copy, crosshair visibility and dual capture. The alphabet is `23456789ABCDEFGHJKMNPQRSTUVWXYZ`. The final digit is `(2 + 3 × high + 7 × low) mod 31`. For example, `224J` requests a target name and `243H` requests all six features. The earlier SC1 format remains readable. Removing a legacy off request can restore date and clean-copy preferences, but never turns selfie capture back on. A legacy target becomes a request for a name. The simulator smoke test exercises every nonempty combination and all single-character substitutions.

After recording, tap **save** to send the clip directly to Photos. Save, Edit and Recent clips start with the recording’s own settings, including accepted host choices. **Edit → Clip options** changes only this export. Set defaults for future recordings in Mods. Both editors have Vertical and Landscape picture buttons. Basic also shows them before editing. Captured describes how the phone was held.

Turn on **Record yourself** to capture the front camera alongside the rear camera with sound. Scope uses the 0.5× lens and its own saved aim on supported phones. Handheld keeps its separate front camera setting. In Scope, four live-only corners mark the selected crop in either orientation. If the front camera drops out, the rear keeps recording. Choose **Bubble** or **Split** in Advanced Mods or in Edit after filming. Edit offers front layouts only when the selection includes front footage, and End on me only when the ending exists. Both editors offer **Stats** and **Clean** for rear-only playback.

**Date and time** controls both the live and saved clock. **Target name** adds a label such as **TARGET: Blue Team**. The default stays on this phone and is excluded from iCloud Backup. Clear it in Mods for future recordings or in Edit for one clip. Anyone who sees the exported video can see its labels.

The live HUD shows the current time and a zero timer while idle. The hollow REC dot fills red during recording. The exporter uses the recording date and source time through trims and slow motion. Stats, Split and Bubble share the REC indicator, timer, zoom, corners, speed, filter name and orientation settings in Advanced → Display and Edit → Clip options. Zoom shows the starting magnification. Camera buttons stay off the video.

**Crosshair** shows or hides the mark live and on Scope clips. Handheld starts without a mark unless the host requests one. Choose **Mods → Aim → Edit crosshair** to change its style. **Adjust aim** shows a temporary calibration mark.

## Test the updated app

1. Open in portrait. It should stay idle. Tap the gear for **Mods**. In Handheld under **Clip options → Record yourself**, verify Off on a fresh installation or after upgrading from Hidden. Existing Bubble and Split selections should be preserved.
   Close Mods with Done or tap outside the drawer. Switching between Bubble and Split should preserve the session and zoom. Turning front capture on or off reconfigures the session and keeps the last rear frame visible until ready. After selecting Off, record a clip and verify that Bubble and Reaction exports are unavailable.
2. Enable **Raise to record** in **Mods → Camera**. Lower the phone briefly, then hold it upright. Raise to record waits for a stable angle change. Lower to stop an automatic recording. Test manual start and stop separately. Manual recordings ignore tilt. On iOS 17.2 or later, test a volume button while the camera is active.
3. Tap an available zoom shortcut or slide upward from the shutter. Release to keep recording. Turn sideways before starting a second clip. Orientation is fixed at the start of each take. Check both landscape directions. Live Split keeps the front view above the shutter in portrait or on the left in landscape. In the saved Split the rear view comes first. The gear drawer follows the camera. Check the default vertical review and select landscape for a second export. Rotate the phone either way for full-screen playback. Tap to pause, then use the arrows to return to editing.
4. Try a clap to check sound sync. Choose **start over** and verify the clip stays in Recent clips without reaching Photos. In Basic, tap **edit** and check that format choices and orange trim handles appear. Enable Advanced in Mods. Drag the orange handles, choose **half** or **quarter**, then drag the blue block and resize its ends. Tap the preview to play the cut. Choose **off** to remove slow motion.
5. The initial rear-only Handheld look is **Stats**. Choose **Edit → Clip options**. Stats overlays recording details on full-frame video. Clean hides the stats and keeps the same framing. With a front recording, Bubble appears on the right below the timer and Split puts the front camera below the rear view in portrait and to its right in landscape. Switch between **Vertical** and **Landscape** to compare the same frame. Verify all four edges remain visible and the framing switch is hidden. Pause and change layouts to verify the same frame is shown. Turn off **Crosshair** if you want an empty center. Test both a short clip and a longer recording.
6. From Preview, try **Share** before saving. Cancel, choose **save**, allow Photos access and check for **Saved** with a checkmark. Tap **Share** in the header. Cancel sharing and verify the saved clip remains. With **Also save a clean copy** enabled, both orientations should also produce a separate plain rear-only copy at normal speed, trimmed to the chosen range. The share sheet sends the selected format. Turn sideways with Share open, close it, and verify the player and actions are centered side by side. Simulate a secondary write failure and use Retry clean copy. Only the missing copy should be added.
7. Temporary exports clear on leaving review or the next app launch after interruption. The app keeps a versioned JSON preference record. See AUDIT.md for feature decisions, differences and remaining checks.

## Simulator check

For the host quick save check, accept **243H** at first launch on a fresh simulator. Relaunch with `-checkMovie -quick -hostCapture`. Tap **Save** without editing, enter a target name and allow Photos access. Check both videos in Photos. The blue rear view should include the target, recording clock, crosshair and orange front bubble, then a splash and the orange ending. The second video should show only the blue rear view. Repeat on a real iPhone using the camera and manual stop without launch arguments.

Use `-checkMovie -quick -scopeReview -advancedEditing YES -saveAs` to inspect the Scope layout controls. Use `-checkMovie -checkScope -checkPair` for a short synthetic dual recording. It checks aim and zoom, layout changes, the upper-right bubble and rear continuity after a simulated front dropout across three rotations. Real camera timing and thermal behavior require hardware.

Run a Debug simulator build with **Product → Scheme → Edit Scheme → Run → Arguments**. Add `-checkMovie` to generate synthetic rear and front feeds and an audio test tone. The test exports each layout and writes its result to `tmp/check.txt` inside the simulator app container. Add `-sixty` to test 60 fps input, `-sideways` or `-reverse` for a landscape take and `-fullReview` for rotated playback. Add `-advancedEditing YES -saveAs` to display Clip options, or `-advancedEditing YES -timing -slow` to inspect slow motion. Use `-demo -mods -advancedEditing YES -aimMods` or `-demo -mods -advancedEditing YES -displayMods` to preview the other Mods tabs. For UI only, launch with `-demo` and optionally one of `-mods`, `-recording`, `-editor` or `-sideways`. Use `-demo -split` or `-demo -bubble` for labeled test feeds. Add `-sideways` or `-reverse` for opposite landscape directions. Remove these arguments before normal testing.

## TestFlight

1. Use an Apple Developer Program team with upload access. In App Store Connect, open **Apps**, then select the existing app record or create an iOS app with **+ → New App**. Match its bundle ID to the signed target. Use a unique internal SKU for a new record.
2. In Xcode confirm the team, identifier, version and build number under the target. Before each new upload, set Build to the last uploaded build number plus 1 in both configurations. Keep the same number for local rebuilds before upload. Select a physical iPhone or **Any iOS Device** as destination, then **Product → Archive**.
3. In **Window → Organizer → Archives**, select the signed archive. Use **Validate App** first. Choose **Distribute App → App Store Connect** and follow the upload prompts. Use normal App Store Connect distribution if external testing is planned.
4. After processing, open **App Store Connect → Apps → Splashy Cam → TestFlight**. Answer any export compliance questions accurately and fill in test information. Add the build to an internal group for team members. For friends outside the team, create an external group, add the build, submit for beta review if requested, then invite by email or public link. Testers install Apple's TestFlight app and accept the invitation.

[Apple’s distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) · [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)

## Recent clips checks

- Run `-checkMovie -quick` to check backup exclusion, recovery, capture metadata, byte equality, scratch cleanup, expiry and permanent deletion. The time tests use a separate folder.
- Run `-checkMovie -interruptMovie`. When `tmp/check.txt` reads READY, stop the process within 60 seconds. Relaunch with `-demo -mods -recent` and play the recovered clip. Only complete fragments can survive.
- On an iPhone, lock the screen while recording, reopen the app and check playback and sound. Repeat after trimming, leaving review, saving and relaunching. Delete now should remove only that original. Check low storage on a test device. Below 1 GB or an estimated 90 seconds left, the camera warns. The estimate uses capture dimensions, camera count, elapsed time and room for a rendered video and Photos. Enabling the clean copy reserves more space. Less than five estimated seconds prevents starting. Use Recent clips or Recheck on the storage warning. Confirm the preview remains live. Reaching zero stops the take early. Actual storage varies with video content and slow motion.
- Repeat the interruption check with `-withSound`. For the eight-second fixture, expect about seven completed seconds in both cases, with audio preserved for the sound fixture. A recovery notice should appear in Recent clips and review.
- Use `-checkMovie -quick -advancedEditing YES -saveAs -target` to inspect labels on a small simulator with large text. On an isolated simulator, `-checkMovie -quick -recentSave` exercises the real Photos save flow with a generated clip.
- With Auto-Lock at 30 seconds, check that the live camera and active saves stay awake and that normal lock behavior resumes in Mods, after review or on backgrounding.
